# 第三阶段P3-D1：单气室真实气量记账

日期2026-09-24，Claude Opus 5.5，worktree分支`claude/v2-p3d1-2026-09-24`（基点main `48b550c`）。本批按第三阶段设计`docs/handoff/v2-world-phase3-design-2026-09-23.md`D节的单气室部分与J节P3-D1行，把每只球的气量n作为已提交状态接入data原型`World.swift`：命令与漏气、自动充气、过充恢复都走P3-0 `InputSchedule`的速率通道，段内精确积分、段终点取值；P3-M的充盈映射Φ（`P3GasMediumMath.swift`的`P3FillMap`，未改）把n换成驱动面积目标与材料参考的fill；`gasInputWork`按决策277对n记账；读数、Q24打结与解结事件、Q58第20条的变质量速度更新。选定组合与编排者裁决沿用决策273到279（`.sharedCavity`、`.boundaryIntegratedBarrier`、`.compressionResistant`、只保留knot距离边、270质量与阻力、271 tau=0.04、dt=1/120s每帧2子步、outer预算8、h=1e-5m、直弦或求解折线认证、输入功用段终点导数规则、离散开关按`admissionEnergy`口径、`VECLIB_MAXIMUM_THREADS=1`、data诊断默认全开），需求口径按Q58建议默认。摩擦（P3-A）与层级（P3-C1）在别的轨上，本批动态都是μ=0。结论只限下文列出的夹具与场景。

续做说明：前一位实现者因需求方要求让出本机性能被停止，已提交`cc7bc7a`（`WorldGas.swift`、World接线、GS1a至GS13、R111至R135、1.x oracle与动态runner），未提交的动态与数学中间输出由编排者存为`cf13b84`。本次核对后：`cc7bc7a`的代码与门成立（GS1a至GS13全过，W与G行与P3-B一致）；WIP的`math/green.log`在G5处中断、动态结果虽与最终代码的同名模式逐位一致（CPU计时除外）但runner未按固定提交编译、也没有cycle32与coast，全部删除后按固定提交重跑；R112、R125、R129、R130四个红控在`-warnings-as-errors`下根本编译不过（未用变量或变量不再被修改），R123、R135因本次改动失锚，均已重写；R129的预定门从「GS6 GS7」改为GS6（气嘴λ_std不影响标准态质量，GS7本来就不该变红）。本次新增：液体占用口径（登记时给定的固定液体体积进入Φ、占用率、命令的气量目标与质量）、GS7的半大气压检查、GS14与红控R136至R140、GS6中Hermite带差异的INFO行、动态的cycle32与coast两种模式、1.x oracle的第二个协议（过充恢复与toStandard重叠）。

提交：代码、门、红控diff、runner与oracle为`ac1ea04`；本README、`math/`日志与`dynamics/`结果为其后的提交。绿门日志由`math/run-math.sh`（`RED_LIST="R111 R140"`）在与`ac1ea04`逐字节相同的工作区上生成，运行前后核对了六个Swift源文件的SHA-1未变；动态runner以`SOURCE_COMMIT=ac1ea04`从该提交用`git show`提取源码编译，逐帧增量写盘，每条ndjson表头记该提交、任务号`P3-D1-GSD`与开始时间。全量红控R1至R140待编排者重跑。

## 实现

### 模型

- 状态：每只登记为气体球的body有一个`WorldGasCell`（`WorldGas.swift`），已提交状态为气量n（mol）、打结状态、Q24自动解结的待发标志、自动充气与按住充放气开关、Kernel质量当前对应的惯性质量与重量惯性比、自登记以来的累计输入、累计流出与经气嘴放出量（后者只计数，推力属P3-D3）。液体体积V_L在登记时给定并在本批保持不变（液体输入属P3-E），它进入充盈映射、占用率、命令的气量目标与质量。n与位置、速度、参考进度、inputTime在同一次原子提交中写入；段失败时World逐位不变，已铺开的速率通道留作待执行输入。
- 资产登记：`WorldGasRegistration.make`把1.x `MeshInstantiation.makeRegions`与`GasNetwork.init`对单腔资产的构造逐条移植：各区域的有符号标准面积、A_defl=A_std/λ_std²、只含膜边不含闭合弦的l0、团块或管状体积系数、决策74的非气嘴喉道厚度对齐、气嘴λ_std按腔标准膜压用48次二分重新求出；腔的声明响应是P3-M的`P3ChamberResponse`（体积与λ用1.x持有气体的腔多边形，目标面积用整块材料的全部环）。多腔资产（donut六腔）登记时拒绝，属P3-D2。
- 固定标准与极限气量：n_std=N(0.5;s=50,标准空气,V_L=0)、n_max=N(1;同上)是`P3ChamberResponse`的属性，与当前环境无关（设计C14）。有液体时命令的气量目标是「与液体合起来恰为一份容量」的`(1-V_L/V_goal)·n_goal`，V_goal取V(0.5)与V(1)；无液体时它逐位等于n_std与n_max。
- 充盈映射：登记时按s=50、设置中的p_env与V_L建P3-M的`P3FillMap`（三段分支、N(f)在[f_L,1]上的反函数）。气体路径上每段取段终点气量n1=n0+Δn^in，令Kernel的fill=Φ(n1)，它同时决定共享腔面积目标与271材料参考，所以气量按真实命令记账后经声明映射驱动2D面积目标，fill不再是命令本身。
- 速率通道：`GasRateChannel`保存分段常数速率片与零时长冲量，段[t0,t1]的输入是精确积分；命令从已提交的inputTime起加片（与1.x `GasNetwork.ramps`累加同义），零阶保持模式下一帧的通道量整份进入含帧首的那一段。
- 段输入整形（`WorldGasPieceInput.make`，只读已提交状态）：按1.x次序依次为通道量、自动充气（到标准气量目标即停）、按住充放气速率`p·V_single/(RT·0.5s)`（禁止过充时截到剩余容量）、球皮漏气与气嘴漏气`p·rate/RT`、过充恢复（滑块/100·(n_max-n_std)/0.2每秒，降到n_std为止），最后是95%扣减上限：本段全部扣减超过段起点气量的95%加本段加入量时按比例缩小各扣减项。所有项都是规定输入，不依赖段内未知量。
- 变质量：每段起点、构造惯性目标之前，按已提交的n0用1.x公式重算惯性质量`M=m_latex+nM_air+ρ_wV_L+C_aρV(f)`与重量质量`m_latex+nM_air+ρ_wV_L-ρV(f)`（V为全部区域在声明fill下的1.x体积），Kernel粒子质量整体乘以r=M(n0)/M（保持270的份额）。r>1时新增质量取自静止的来源，动量守恒，速度乘1/r，损失的动能`KE(1-1/r)`记`massAccretionLoss`（耗散，≥0）；r<1时速度不变，流出物带走`KE(1-r)`，记`massOutflowKinetic=-KE(1-r)`（负输入）。重力因子用W/M。这就是Q58第20条的默认。
- 输入功：`gasInputWork`按决策277的段终点导数规则取u=n：`(∂E/∂n)(x1;n1)·(n1-n0)`，E为x1处随fill变化的储能项（共享腔行与材料能，惯性、阻力与D_mat不进），导数用n0一侧的二阶单侧差分`(3(E(n1)-E(n1-d))-(E(n1-d)-E(n1-2d)))/(2d)`、|d|=min(1e-6·n_std,|Δn|/2)，先做差再组合，所以平的分支恰好记0，fill在n1处的折点从本段自己的一侧逼近。气体球不再进入P3-0的fill差分，二者不重复记账。
- 读数（每段提交后，`WorldGasRecord.readings`）：气量、本段各来源输入、分支、fill、气室平衡总压P与1.x口径的`pressureDeltaPa=P-p_env`、化学势、占用率`n/n_std+V_L/V_std`、1.x的`fillRatio=n/n_std`、极限比n/n_max、打结状态、惯性质量与重量惯性比。
- 打结与解结事件（`WorldGasEvent`）：`setNozzleTied`发tie或open；`autoTieOnInflate`打开时，未打结的球收到once、toStandard、toMax或按住充气时先发autoTie并解除待发（1.x `PhysicsWorld.inflate`）；每段提交时，气量与液体都低于标准量1%且待发时解结一次（autoUntie），并解除待发，气量回到1%以上才重新待发（Q24与1.x `endSubstep`第8步）。登记时气量低于1%的球不待发。

### 与World的接口

- 新存储属性`gas`（`WorldGas`：每球可选的气室、速率通道、设置、已提交事件日志、零阶保持帧），与body状态一起写入。`registerGas(body:registration:tied:molePath:liquidVolume:)`以已提交fill给出n=N(fill;V_L)；`setGasSettings`设1.x的气体设置字段（环境在第一只球登记后固定，环境通道属P3-E1）。
- 命令（到达即作用于inputTime起的通道）：`gasInflateOnce`（1.x `addPuff`，771.12mL环境口径经0.1s平滑，平滑为0时是冲量；禁止过充时截到剩余容量）、`gasDeflateOnce`（1.x `removePuff`单腔，不超过尚未排定扣减的气量）、`gasRamp(to:)`（toStandard、toMax、toEmpty，1.x `rampTotal`，从已提交加已排定的气量线性过渡到目标，时长取`effectiveTransitionDuration`；禁止过充时toMax无效，自动充气中toEmpty无效）、`gasAutoInflate`、`gasHold`（IF-3按住充放气）、`setNozzleTied`。
- fill水平命令的取舍：气体球的`setFill`直接报前置条件错误，fill只由Φ(n)给出；不保留fill水平命令作对照口径，也没有兼容层。未登记气体的球照旧用P3-0的fill通道，第二阶段与P3-0、P3-B的全部门都走这条路。
- 旁路（设计GS1a）：登记后从未有过气体输入的球`onMolePath=false`，World不求Φ、不改质量与重力因子，与不登记的World逐位相同；第一段非零输入把它永久切到气体路径。`molePath:true`登记时立即走气体路径（GS1b）。
- 段：`advanceSegment`在试探状态上依次调用`prepareGasPiece`（本段输入并切换路径）、`applyGasMassUpdate`（变质量，先于惯性目标）、`gasPieceFill`（段终点fill），接受后`gasInputWork`（在提交前的试探状态上）与`commitGasPiece`（n1、累计量、自动充气停止、Q24、剪掉已过去的通道片）。拆分子段各自在自己的区间取输入。冻结现场新增`inputMoles`。诊断`WorldSegmentDiagnostic.gas`（`WorldGasRecord`）带两条质量行、气体输入功与读数和事件；`gasInputWork`行在已有的fill项上加上气体项。seed、接受检查与island不因气体改变；设计D.3「接受检查n≥0」由95%上限保证，提交时以前置条件兜底。
- `Kernel.swift`、`P3GasMediumMath.swift`、`P3ContactMath.swift`、`PortableSparseCholesky.swift`、`KernelTests.swift`未改；`Sources`、`Tests`、`Package.swift`、`Resources`未动。

## 门与红控

### 回归门

`math/run-math.sh`的绿门部分（`ac1ea04`）：两种后端KernelTests 59/59，日志与`phase3-p3b-grab-2026-09-24/math`逐字相同（`Kernel.swift`未改）；四份WorldTests各73/73（W1至W51、G1至G9、GS1a至GS14）；确定性哈希的两份日志（`green-dh.log`、`green-portable-dh.log`）去掉GS行与RESULT行后与P3-B的对应日志逐行相同，非确定性哈希的两份只有W2旧实现对照行不同（该行随进程哈希种子变化）；W50（装配、pattern、求解、CCD与剖析场景对1098087逐位哈希）照常通过；P3-M接触数学单元门12/12，日志与P3-B逐字相同。即没有气体球的World与基点逐位相同；登记了气体但没有气体输入的球由GS1a单独证明逐位相同。

### 新门

夹具除注明外是round（271面构造、只保留knot距离边、270质量与阻力、tau 0.04），以第二阶段质量表的标准态惯性质量与重量惯性比建World，再登记`round.balloonmesh`的气体；零重力的门注明。设计D.4中适用单室的是GS1a、GS1b、GS3、GS5、GS6、GS7与GSD4b的解结部分，其余为本批补充。

|门|内容|结果|
|---|---|---|
|GS1a旁路逐位|normal与deflated两帧，带重力、阻力、tau、非均匀速度场与P3-B抓取移动，10帧：登记气体（并在normal上打开已到标准量的自动充气）的World与不登记的World逐段比较状态、质量与六个账本行的位模式；气体行全为0|逐位相同；自动充气在n_std处当即关闭，球保持旁路|
|GS1b气体路径|同一球以`molePath:true`登记（n=N(0.5)），10帧后与旁路比较位置、质量与重量惯性比（1e-12、1e-14、1e-14），fill差≤1e-15|位置相对1.3e-15、质量2.8e-15、重量惯性比1.2e-15、fill差0；n恰等于n_std|
|GS3守恒|once、deflateOnce、toMax、按住充气与放气，开球皮与气嘴漏气，72帧，1与4子步：每段n增量恰等于各来源之和，累计输入与流出闭合到1e-12，命令量全部进入，1与4子步末态n相同（1e-12·n_std）|72与288段，排定量2.52151512849228两者相同，末态n差1.5e-14mol|
|GS5拆分一致|W41的软扇形夹具登记为气体球（乳胶质量取使n_std处惯性不变），一帧toMax斜坡，以64子段为参考：各拆分n相同（1e-13），1、2、4、8子段末态误差相邻比1.6至2.4，输入功误差单调下降，零阶保持比值<1.3；round只报告|扇形斜坡比值2.25、2.24、2.25，零阶保持1.28、1.21、1.13，输入功误差6.1e-8降到7.8e-9；round斜坡2.20、1.27、2.20|
|GS6登记|六个单腔形状的区域常数（面积、A_defl、λ_std含气嘴重算、l0、厚度、体积系数、V_std）对1.x oracle（1e-12），11个fill上Φ(N(f))=f（1e-12），round与notes的气室目标曲线等于Kernel面积目标（1e-12），donut被拒；另报告Hermite带差异（INFO）|常数相对差0；反函数最坏2.2e-16；面积目标1.3e-14；round带内`|g-A_goal(Φ)|`最大9.4e-5·A(1)，N(1)下方相对斜率0.019|
|GS7固定标准气量|n_std对1.x `standardMolesPerChamber`、移植的1.x极限气量对oracle（1e-9），标准态质量对第二阶段质量表（1e-12）；World中三次放气后toStandard、同帧toMax再toStandard都停在n_std（1e-12）且fillRatio为1；0.5标准大气压下从normal帧toStandard也停在同一n_std，此时fill>0.5|全部0差（质量1.4e-15）；n_max/n_max,1x为0.99966至1.00701；半大气压起点0.521n_std，终点恰为n_std，fill 0.819|
|GS8输入功|toMax一段的记账对x1处`storedEnergy`在Φ(n)上的中心差分（1e-5）；N(1)折点：从下方到达N(1)的段记向后导数（非零，1e-3），极限段内的段记恰好0|相对差1.1e-7；折点1.02960对1.02960；极限段0|
|GS9读数|标准态P、ΔP、占用率、fillRatio、极限比与分支等于映射状态；ΔP对1.x参考几何平衡压（oracle第120帧，1e-9）；超过N(1)后分支为limit、fill为1、`P=nRT/V(1)`|ΔP 4410.26363Pa，对1.x相对7.3e-12（1.x快照口径4410.10Pa）；极限段ΔP 112463Pa、极限比1.0035|
|GS10输入整形|自动充气量与到n_std截断、过充恢复速率与到n_std截断、两种漏气、按住速率、95%上限、零阶保持整帧进首段、禁止过充时once截到剩余量与toMax无效、自动充气中toEmpty无效、放气受已排定扣减限制；World中10倍速自动充气停在n_std并自行关闭|全部成立；95%上限时本段总量恰为-0.95n0；自动充气停止处n恰为n_std|
|GS11打结事件|从放气态（未打结、未待发）toStandard自动打结一次，toEmpty在n首次低于1%的那一段自动解结一次，空时手动打结保持打结，已打结再充不再打结，解开后再充再次打结|事件序列autoTie、autoUntie、tie、open、autoTie；解结段n由1.67%降到0.83%|
|GS12变质量|toMax与toStandard各一段起点：质量按r缩放，增质量时动量守恒（1e-14）、速度为v/r、损失`KE(1-1/r)`；减质量时速度逐位不变、流出行`-KE(1-r)`；重量惯性比为n0处的1.x式；World下一段记的两行与独立计算逐位相同|r=1.058时损失1.80e-4J、动量不变；r=0.99958时流出-1.06e-6J|
|GS13账本|零重力、阻力与tau、非均匀速度场，toMax与从max帧toStandard各12帧：`ΔKE+ΔΠ+耗散+massAccretionLoss-gasInputWork-massOutflowKinetic`在16子步时不超过所记各行绝对值之和的5%且比8子步小；去掉两条质量行时账本明显不闭合|toMax残差-4.75e-4与-3.65e-4J（行和0.32J）；toStandard-5.6e-7与-3.5e-7J；质量行1.3e-3与9.0e-5J|
|GS14液体占用|V_L=V_std/4、禁止过充：normal帧登记n=0.75n_std、占用率1、fill仍为0.5（干映射下同样的n只到0.444）；占用率1时toStandard与once都不排定；两次放气后toStandard回到气量目标；惯性与重量含ρ_wV_L；自动充气停在气量目标；允许过充后toMax停在`(1-V_L/V(1))n_max`且f=1；toEmpty只放气，液体使球不算空，不解结|全部成立；惯性质量3.765kg（干0.026kg），极限气量目标0.897n_max，放空后n=0.18%n_std仍打结|

### 红控

R1至R110是`phase3-p3b-grab-2026-09-24/math`的故障，按当前`World.swift`重生diff；逐个核对了改动行与P3-B的diff逐行相同，只有R33、R56、R58三处因本批改了同一行而把新行一并写进去（改动的语义不变），R62上下文随新行变化。本批新增R111至R140：

|红控|故障|预定变红|命名门核对|
|---|---|---|---|
|R111|每个气体球都走气体路径（无旁路）|GS1a|GS1a|
|R112|段终点fill取Φ(n0)而非Φ(n0+Δn)|GS5|GS5（扇形斜坡不再一阶）|
|R113（设计RD2）|气体通道总是零阶保持|GS5|GS5|
|R114|增质量时速度不变|GS12|GS12（动量改变）|
|R115|增质量损失记0|GS12|GS12|
|R116|减质量时也把速度除以r|GS12|GS12|
|R117|流出动能记0|GS12|GS12|
|R118|重力因子不按n重算|GS12|GS12|
|R119|单侧差分取在n1的另一侧|GS8|GS8（N(1)下方记0）|
|R120|输入功多加化学势项μ·Δn|GS8|GS8|
|R121|气体球同时进fill差分（重复记账）|GS8|GS8|
|R122|去掉95%上限|GS10|GS10|
|R123|自动充气不截到n_std|GS10|GS10|
|R124|过充恢复速率漏除0.2|GS10|GS10|
|R125|禁止过充时once不截断|GS10|GS10|
|R126|解结不看待发标志|GS11|GS11|
|R127|斜坡命令不自动打结|GS11|GS11|
|R128|l0计入闭合弦|GS6|GS6|
|R129|气嘴λ_std不重算|GS6|GS6|
|R130|漏掉决策74的喉道厚度对齐|GS6|GS6|
|R131|占用率按n_max计|GS9|GS9|
|R132|斜坡不计已排定的气量|GS7|GS7|
|R133|放气不受已排定扣减限制|GS10|GS10|
|R134|第一段输入不离开旁路|GS7|GS7|
|R135|解结门限取1%的n_max|GS11|GS11|
|R136|充盈映射不计液体|GS14|GS14|
|R137|斜坡目标不计液体|GS14|GS14|
|R138|质量不含液体|GS14|GS14|
|R139|自动充气与按住充气截到n_std而非气量目标|GS14|GS14|
|R140（设计RD9的环境版）|标准气量目标按当前环境的N(0.5)|GS7 GS14|GS7、GS14|

「命名门核对」是本次逐个单独编译（`-warnings-as-errors`）每个故障、只跑预定的门（`WORLD_TESTS_ONLY`）的结果，全部30个都让预定的门FAIL，见`math/red-named-gates.log`；同法核对了重锚的R33（W34）、R56（W39、W41、W42、W43、W45、W49、W50）、R58（W39、W41、W42、W43、W45、W47、W50）与R62（W43、W50），预定门取P3-B全量日志中它们各自变红的门，全部命中。`math/red-R111.log`与`math/red-R140.log`是经`run-math.sh`跑全部73门的两例（各只有预定的门FAIL）。设计的RD1、RD4至RD8属多气室与气嘴，RD3、RD6属推力，都不在本批。**全量红控R1至R140待编排者重跑**（约1小时，本批没有启动）。

### 重放

`bash data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d1-gas-2026-09-24/math/run-math.sh`从工作区重建并跑两种后端的KernelTests、四份WorldTests、P3-M接触数学单元门（须12/12）与R1至R140（四路并行、单线程Accelerate），日志写在`math/`；每个红控日志至少有一条FAIL，R92至R140必须让预定的门FAIL，否则该行标`CHECK FAILED`。`RED_LIST`只跑指定红控，`SKIP_GREEN=1`跳过绿门；单门自测加`WORLD_TESTS_ONLY="GS7 GS14"`。1.x oracle：`oracle/run-oracle.sh`（把未改的`Sources/BalloonCore`编成Swift 5模块，约1分钟）重写`registration-1x.json`、`cycle-1x.ndjson`与`recovery-1x.ndjson`，本次重跑时前两个与`cc7bc7a`的文件逐字节相同。动态：`SOURCE_COMMIT=ac1ea04 dynamics/run-gas-dynamics.sh`（六种模式共约3.5分钟）后自动运行`analyze-gas-dynamics.py`写`gas-dynamics-summary.json`与`analyze.log`。

## 动态

round，271面构造、只保留knot距离边、270质量与阻力、tau 0.04、零重力、μ=0、单线程Accelerate，1.x默认气体设置（0.5s过渡、单次充气0.1s平滑、过充恢复在默认滑块、漏气关）。runner为`dynamics/GasDynamicsMain.swift`，汇总`dynamics/gas-dynamics-summary.json`。残差为`ΔKE+ΔΠ+阻力+材料+手耗散+massAccretionLoss-gasInputWork-handWork-massOutflowKinetic`的累计值，负值是隐式Euler的数值耗散。

**cycle（设计要求的充放气全程）**：从放气关键帧（fill 0、n=N(0)=1.34e-5mol、未打结、未待发）开始，1/120s帧、2子步，第0帧toStandard、第180帧toMax、第360帧toEmpty，共541帧，与1.x oracle同一协议。另以8与32子步重跑（cycle8、cycle32）。

- 全程541帧完成，0交叉、0反向三角；只有第420帧（放空后第一帧）拆分一次后通过，cycle8与cycle32零拆分。
- 事件：第0帧autoTie、第419帧autoUntie，各恰好一次，与1.x的解结帧相同（1.x第419帧由打结变为未打结）；三种子步下解结时刻为3.5000、3.4969、3.4964s。
- 气量在三段斜坡内都单调（toStandard、toMax上升，toEmpty下降）；单帧面积变化最大为单帧目标面积变化最大值的0.70倍，没有无原因的跳变。惯性质量在0.0028至0.116kg之间变化，重量惯性比0.094至0.993。
- 分支：cycle只进过正常段（toMax被过充恢复抵住，n最大3.1476mol，比N(1)=3.1686低0.7%）；cycle8与cycle32放空后进入放气态以下段。
- 账本：各阶段残差随子步（2、8、32）下降：toStandard 6.4e-2、9.0e-3、1.0e-3J；标准保持-4.1e-3、-6.7e-5、-2.4e-5J；toMax 3.6e-3、-3.0e-4、-1.9e-4J；极限保持-2.9e-5、-1.8e-7、-7.0e-8J；toEmpty -1.58、-0.72、-0.36J；放空保持-0.12、-0.037、-0.0093J；全程所记各行绝对值之和约9.7J。残差集中在toEmpty的最后两帧（2子步时第418帧-0.11J、第419帧-1.41J）：接近放空时Φ(n)很陡，第419帧的面积目标在一帧内由0.0139降到0.0045m²，球的净面积只到0.0124m²，共享腔行储能在该帧升到0.91J，随后几帧由材料耗散放掉；这一帧的残差是隐式Euler对这次近似阶跃的数值耗散，只随子步按约h^0.5下降（每4倍子步约减半）。其余阶段一阶或更快收敛，账本在这些阶段闭合。质量两行：增质量损失合计0.047J，流出动能-0.0081J。

**grab与move（充气中被抓着移动）**：round normal，按P3-B在顶部外环顶点抓取（grab）或以移动锚点按下（move），光标以0.3m/s沿+x匀速，1/240s每步一段共1.5s；t=0.2s toMax、t=0.9s toStandard。

|量|grab|move|
|---|---|---|
|完成、拆分、交叉、反向|360段、0、0、0|360段、0、0、0|
|惯性质量范围|0.0298至0.116kg|同左|
|增质量损失与流出动能|2.7e-3J、-8.9e-3J|4.3e-3J、-4.5e-3J|
|气体输入功、手功、手耗散|0.445、0.0124、0.0047J|0.438、0.0113、0.0013J|
|末态残差/所记行和|-5.3e-3/0.92J|-4.0e-3/0.90J|
|锚点跟随误差最大|6.8mm|4.3mm|
|质心速度x（t=0.19、0.45、0.7、0.89、1.15、1.5s）|0.105、0.109、0.175、0.198、0.253、0.249m/s|0.309、0.304、0.300、0.308、0.299、0.300m/s|

move从静止起步后，在t=0.2s开始充气、质量变化近4倍的其余全程，质心速度都在0.275至0.315m/s（光标0.3m/s的±8%）内，手力x分量最大0.38N出现在第0段（由静止加速到光标速度）；也就是手补上了新增质量需要的动量，锚点跟随误差最大4.3mm。grab抓在顶点上，质心速度在-0.014至0.65m/s之间摆动，手力最大0.31N（t=1.41s），这是抓顶点拖动时的摆动，不是质量更新造成的（更新前后动量守恒见GS12与coast）。

**coast（变质量速度更新的直接检查）**：round normal，全部粒子0.3m/s沿+x，无手、无阻力（只剩内力），1/240s每步一段共1.5s；t=0.1s toMax、t=0.8s toStandard。

- 增质量的121段（直到第144段，质量0.0306增到0.1159kg）动量相对初值的偏离最大2.6e-14，质心速度降为`p0/M`=0.0793m/s（实测0.07931，与p0/M_peak相同到1e-13）。这就是Q58第20条「充气时轻微减速」：隐式动量守恒，没有凭空注入动量。
- 其后过充恢复与toStandard使质量减小的169段，质心速度逐段保持（相对偏离最大9.1e-14），动量随质量同比例下降（末态动量0.00236，初值0.00919），流出物带走的动能合计-9.3e-4J；增质量损失合计1.6e-3J（含充气激起的内部运动在后续增质量中损失的部分），动能从1.38e-3J降到9.4e-5J。
- 末态残差-3.8e-3J（所记行和0.87J），0交叉、0反向、0拆分。

## 1.x对照

对照值全部由`oracle/Oracle1xGasMain.swift`在未改的`Sources/BalloonCore`上算出（`oracle/run-oracle.sh`）：`registration-1x.json`是`MeshInstantiation.makeBalloon`之后各区域字段与`GasNetwork.standardMolesPerChamber`、`maxMolesPerChamber`；`cycle-1x.ndjson`是1.x `PhysicsWorld`的round（零重力、默认气体设置，出生标准态后toEmpty并静置3s使Q24解结，之后与2.x同一协议），逐帧记快照的`totalMoles`、`fillRatio`、`pressureDeltaPa`（1.x在当前形态上解平衡），以及同一气量在参考几何上的平衡压差（2.x声明路径的口径，P3-M GM3）；`recovery-1x.ndjson`是另一只出生标准态并打结的round，t=0.1s toMax、t=0.8s toStandard，到1.5s。

- 登记常数：六个单腔形状全部与1.x相对差0；n_std与1.x逐位相同；n_max=N(1)与1.x `maxMolesPerChamber`之比0.99966至1.00701（按设计取N(1)）。标准态质量与第二阶段质量表相对差1.4e-15。
- cycle逐帧（记录k为第k帧后的状态）：

|阶段|气量最大差/n_std|fillRatio最大差|ΔP对1.x参考几何最大差|ΔP对1.x快照最大差|阶段末2.x与1.x|
|---|---|---|---|---|---|
|toStandard（0至59帧）|2.0e-5|2.0e-5|0.16Pa|668Pa|n均为0.64992mol，ΔP 4410.26对4410.26（快照4407.59）Pa|
|标准保持（60至179）|0|0|0|68Pa|同上|
|toMax（180至239）|1.6e-3|1.6e-3|69Pa|9539Pa|n 3.1476对3.1487mol，ΔP 110350对110419（快照111385）Pa|
|极限保持（240至359）|1.6e-3|1.6e-3|69Pa|1102Pa|n 3.1056对3.1067mol|
|toEmpty（360至419）|1.6e-3|1.6e-3|2119Pa|2119Pa|n 4.7e-4对0mol，ΔP 2119对0Pa|
|放空保持（420至540）|7.3e-4|7.3e-4|2119Pa|2119Pa|同上；2.x净面积0.004508m²，1.x腔面积0.003981m²|

  toMax与极限段的气量差来自极限目标不同（2.x的n_max比1.x小0.034%，过充恢复又按`n_max-n_std`定速）；对1.x快照口径的ΔP差是1.x在瞬时形态上解平衡、2.x按声明路径取平衡压，属读数口径不同，与参考几何口径只差69Pa（0.06%）；放空端的差见「与设计的出入」第4条。打结状态逐帧一致。
- recovery协议（1.x第k帧对2.x coast第2k+1段）：气量最大差1.6e-3·n_std（同上，来自n_max），末态n 0.629176对0.629167mol、fillRatio 0.96808对0.96807，打结状态一致。两边都在toStandard时按命令当时的气量排定斜坡、过充恢复在斜坡期间继续扣减，所以都比n_std低3.2%后停住：这是1.x的语义，2.x照搬。

## 与设计的出入

1. 目标面积没有用P3-M的Hermite过渡。设计M13要求g_k(n)在`[N(1)(1-δ_s),N(1)(1+δ_s)]`内三次Hermite过渡，使U_k对n为C1；本批World以fill=Φ(n)驱动Kernel，目标是`A_goal(Φ(n))`，在N(1)处只有C0。理由：Kernel只接受一个fill，它同时决定每个三角的面积目标与271材料参考，设计的X_mat按Φ(n)取值，二者在带内不是同一个fill；K=1时n是规定输入，不是Newton未知量，C1只在P3-D2把传质q作为未知量时才需要（P3-M README「与设计的出入」第7条同一判断）。代价：round在带内`|g(n)-A_goal(Φ(n))|`最大为A_goal(1)的9.4e-5，N(1)下方的相对斜率`(dA/dn)(N1/A1)`为0.019，在N(1)处跳到0（GS6的INFO行）；输入功的单侧差分在该折点从本段一侧逼近（GS8）。P3-D2接入q时需要在Kernel里把面积目标与材料参考分开，或按「有效fill」实现过渡。
2. `gasInputWork`不含气室势G_k。设计0.4把G_k列为受影响的项；G_k不含x，气量由命令规定时它的变化`G(n1)-G(n0)`只出现在输入与储能两边并相互抵消，所以本批账本的储能Π与输入功都不含G_k。传质（P3-D2）使n成为内部自由度后G_k才进入Φ与账本。
3. 质量按声明fill下的1.x体积重算（`regionVolume(fill:Φ(n))`），不是1.x `updateMasses`用的当前几何体积；每段在段起点按n0更新，比n滞后一段；粒子质量整体按比例缩放，保持270的份额，不按1.x把气体质量平分到腔顶点。
4. 95%扣减上限（设计D.2的输入整形）使toEmpty结束时留下最后一段起点气量的5%：cycle在2子步时停在n=4.7e-4mol（n_std的0.073%，fill 0.0096，ΔP读数2119Pa，仍在正常段），8与32子步时最后一段更短，停在更低处并进入放气态以下段（ΔP读数趋向-p_env）。1.x的`rampTotal`不设上限，恰好放到0并读0Pa。放空后的形态与读数因此随拆分略有不同，这是按设计保留上限的结果；若要与1.x一致需要另行裁定（例如允许n=0或把被截的扣减顺延）。
5. GS7只做了s=50（柔软度通道属P3-F），环境取标准大气压与0.5标准大气压（环境在登记后固定，环境通道属P3-E1）；donut属P3-D2，登记时拒绝。
6. 液体只在登记时给定并保持不变。1.x对过满的球（占用率大于1时toStandard）按比例同时退气与退液；本批只能退气，所以把气量调到与液体合起来恰为一份容量（无液体时与1.x逐位同式），液体部分等P3-E的液体通道。
7. 设计D.4中GS2、GS4、GSD1至GSD3是多气室的门（P3-D2），GSD4、GSD5与GSD4b的推力部分属P3-D3；本批只把经气嘴放出的量（放气位置为气嘴、气嘴漏气、经气嘴的过充恢复）计入`totalVented`与读数，不产生推力。GSD4b的「恰好一次自动解结」由GS11与cycle动态覆盖。
8. 按住充气的自动打结只在`gasHold(1)`时做一次；1.x在按住期间每帧检查，按住中途解开气嘴会被再次打结。
9. P3-B的抓取与移动系数（k、c、F）在按下时按当时的惯性质量取定，按住期间质量变化（grab动态中约4倍）不重算；移动锚点的权重`m_i/M`在整体缩放下不变。
10. 设计`n_max,k=N_k(1)`与1.x `maxMolesPerChamber`不相等（六形状比值0.99966至1.00701），按设计取N(1)，1.x的定义另作对照值保留在登记里（GS7）。

## 限制

- 结论只限round（动态与大部分门）、GS6与GS7的六个单腔形状（登记常数与标准态质量）、W41的软扇形夹具（GS5）与GS14的液体夹具；notes、heart、treble、bunny、rabbit-cookie没有跑充放气动态。
- 全部动态μ=0（摩擦属P3-A）、零重力、单球、无窗口与地面；气体路径下的接触、叠放与窗口挤压没有测。
- 柔软度固定为50（k_r=1），环境固定为登记时的设置；s与p_env随时间变化、换气、液体输入、气嘴流出、推力与喷流都不在本批。
- 放空结束态见「与设计的出入」第4条；接近放空时Φ(n)很陡（1.x团块体积律V∝(A-A_defl)^1.5使面积近似随n^(2/3)变化），toEmpty最后一帧的面积目标在一帧内下降约三分之二，球跟不上目标，储能与材料耗散在该帧剧增，账本残差集中在这里并只随子步缓慢下降（见「动态」）。这是1.x体积律与按气量线性的1.x斜坡共同决定的，1.x同一帧也有同样的面积塌落。
- 读数`pressureDeltaPa`在放气态以下段按定体积理想气体给出，趋向-p_env；1.x在n=0时读0。
- 全量红控R1至R140待编排者重跑；本批只在命名门上逐个核对了R111至R140与重锚的R33、R56、R58、R62，R1至R110的其余diff只核对了能无冲突打上。
