# 第三阶段集成：P3-A摩擦、P3-C1层级与延迟加入、P3-D1单气室气体

日期2026-09-24，Claude Opus 5.5，worktree分支`claude/v2-integ-p3acd-2026-09-24`（基点main `9970847`，已含决策273到279与P3-B抓取）。本批把第三阶段三条已完成审查修复的轨依次合入：P3-A摩擦（`claude/v2-p3a-2026-09-24`，头`058e1b8`，基点`0c6af79`早于P3-B）、P3-C1层级与延迟加入（`claude/v2-p3c1-2026-09-24`，头`eb80f8a`）、P3-D1单气室气体（`claude/v2-p3d1-2026-09-24`，头`b1f5fae`），核对跨功能的组合语义并补门，统一三条轨的红控编号，补跑P3-B待摩擦的两条动态并加一条组合动态。边界阻力实施轨与四条提前轨不在本集成内。`Kernel.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`Sources`、`Tests`、`Package.swift`在合并之外没有改动。结论只限下文列出的夹具与场景。

续跑说明：前一位集成者因会话额度中断，已提交三个合并`c9a4f09`、`32e8f72`、`4f43e67`与组合门`1700be2`，中断时未提交的证据目录由编排者原样存为WIP`2a1d738`（未验证）。本次先核对这些提交：合并与组合门的代码与其提交说明一致，保留不动；WIP中的红控diff、登记表与重生工具可复现（重跑`math/regen.sh`后205个diff与登记表逐字节不变）；WIP中的动态runner与分析脚本完整但从未运行，分析脚本在缺省字段上报错；RX1至RX4的日志是未完成的中间输出。本次的改动为`bd1396f`（W62、W63加强，动态μ=0基线、比对与抽查脚本，删去WIP中的RX1至RX4日志），本README、`math/`日志与`dynamics/`结果为其后的提交。独立审查与对抗核验之后的修复见文末「审查与修复」。

## 合并与冲突

三次合并都用`git merge --no-ff`，冲突一律按「两侧并存、各轨语义不变」解决，每步合并后编译并跑两种后端的KernelTests与四份WorldTests（Accelerate单线程与portable，各带与不带`SWIFT_DETERMINISTIC_HASHING=1`）。

|提交|合入|冲突与处理|验证|
|---|---|---|---|
|`c9a4f09`|P3-A摩擦|`World.swift`：`WorldSegmentDiagnostic`的新字段（P3-B的手账本与P3-A的`frictionDissipation`、`frictionInputWork`、`frictionFrames`）并存；Newton装配先加手项、后加摩擦项；段提交账本两侧的行并存；文件末P3-B与P3-A各自新增的扩展并存。`WorldTests.swift`：门表把W52至W61排在G1至G9之后，辅助函数段并存。P3-A的基点早于P3-B，合并后P3-B的代码不变|KernelTests两种后端59/59，日志与P3-B逐字相同；WorldTests四份70/70；确定性哈希下W1至W51、G1至G9各行与P3-B逐行相同，W52至W61各行与P3-A逐行相同|
|`32e8f72`|P3-C1层级与延迟加入|`World.swift`：错误枚举、诊断字段与文件末扩展并存；装配顺序为手项、分离势、摩擦。`WorldTests.swift`：C门排在W52至W61之后|KernelTests与前一合并逐字相同；WorldTests四份79/79；确定性哈希下C门以外各行与前一合并逐行相同，C门各行与P3-C1逐行相同|
|`4f43e67`|P3-D1单气室气体|`World.swift`：诊断字段、冻结现场、World存储属性（气体状态）、段提交账本与文件末扩展并存。`WorldTests.swift`：GS门排在C门之后，合并测试辅助函数段|KernelTests与前一合并逐字相同；WorldTests四份95/95；确定性哈希下GS门以外各行与前一合并逐行相同，GS门各行与P3-D1逐行相同|

「功能关闭时与各轨基点逐位一致」由上表的逐行比对给出：既有门的输出行里有逐位哈希（W50对装配、pattern、求解、CCD与剖析场景的逐位哈希）与状态读数，合并后逐行不变。动态另见「动态」一节的抽查，三条轨各一条动态在集成源码上与原轨结果逐值相同。

## 组合语义与新门

组合语义的代码改动只有`1700be2`的两处（`World.swift`，其余都是新门）：

1. `frictionFrames`的球对循环加`pairFilter.bodyAdmitted[a][b]`、地面循环加`pairFilter.groundAdmitted[a]`。P3-A原有「延迟的球与外部几何对无帧」（其红控RA7），但P3-A写的时候没有P3-C1的球对三态与移除中的球，合并后排除与延迟的球对、移除中的球对地面仍会建帧。摩擦帧在段起点转换`advancePairStates`之后构造，所以本段起点刚加入的对本段就有帧，本段起点刚排除的对本段没有帧。
2. `WorldSegmentDiagnostic`新增`ledgerInput`与`ledgerDissipation`，把第三阶段全部输入行与耗散行收进同一个定义：输入为`externalWork + frictionInputWork + resampleEnergy + admissionEnergy + releaseEnergy + separationAdmission + separationRelease + gasInputWork + handWork + massOutflowKinetic`，耗散为`dragDissipation + materialDissipation + frictionDissipation + handDissipation + massAccretionLoss`；段p的能量残差为`ΔKE + ΔΠ - 重力功 + Σ耗散 - Σ输入`（Π为`World.storedEnergy`，含E_grab与E_sep）。残差里只剩隐式Euler的数值耗散，随子步数减小。

逐条核对的组合与对应的门：

- 摩擦只对已加入的对：见上1。门W62（跨球、地面、移除中的球与窗、另一层级的窗）。
- 分离势E_sep与摩擦在同一球对上：延迟的对只有E_sep、没有屏障也没有摩擦帧；已加入的对有屏障（h内有摩擦帧）、没有E_sep；加入在段起点，记`admissionEnergy = E_AB(x0)`，两个定义域不相交所以`separationRelease = 0`，当且仅当`E_AB(x0) > 0`时本段有帧。门W63。
- 摩擦与抓取或移动同时作用：`handWork`、`handDissipation`、`frictionDissipation`、`frictionInputWork`都在同一账本里，残差随子步收敛。门W64。
- 气体质量变化与冻结的摩擦：变质量的动量守恒更新在段起点、惯性目标之前；摩擦帧在同一x0冻结，λ来自屏障，与质量无关；所以段后动量减去段起点质量更新后的动量等于h乘隐式Euler在x1处的摩擦力（地面屏障竖直、内力和为0）。门W65。
- 段起点顺序固定（`World.advanceSegment`）：气体输入与变质量更新、末端充盈、手项、对的转换、惯性目标、seed、摩擦帧。同一帧内先改层级后充气与先充气后改层级逐位相同。门W66。
- 所有账本行进同一残差定义：W64闭合手与摩擦四行；W67的(a)闭合分离势的开与关，(b)、(c)闭合气体三行，(d)闭合窗对的释放与加入、外部功与重分跳变四行，(e)闭合转换同段时的摩擦两行。`ledgerInput`与`ledgerDissipation`的15行里，除`dragDissipation`与`materialDissipation`只作为残差的组成、不设「超过残差10倍」的要求外，其余13行各有至少一个夹具要求它超过残差的10倍。删去单行的红控有RX4（`frictionInputWork`）、RX5（`handDissipation`）、RX8至RX14（`separationAdmission`、`massAccretionLoss`、`massOutflowKinetic`、`admissionEnergy`、`releaseEnergy`、`externalWork`、`resampleEnergy`）与RX17（`dragDissipation`）；`separationRelease`、`gasInputWork`、`handWork`、`frictionDissipation`没有单独删去的红控，只由上面的10倍要求覆盖，`materialDissipation`既没有10倍要求也没有红控。

门（编号接续W61，放在GS17之后；数字为本批`math/green.log`，Accelerate单线程）：

|门|夹具|预期|失败判据|本批读数|红控|
|---|---|---|---|---|---|
|W62|(a)两只不同层级的圆盘重叠200mm²，A以0.3m/s穿过B，零重力，默认摩擦；(b)移除中的圆盘静置于地面上方0.5h；(c)移除中的圆盘静置在窗上；(d)back层的圆盘以0.3m/s穿过normal层的窗（C8的窗夹具，默认摩擦），24段|(a)每段步前的段起点没有跨球帧，24段与μ=0逐位相同；同样两盘在同一层级、相距0.5h时有跨球帧；(b)第一段把地面对从admitted转为excluded，此后各段没有地面帧；(c)移除中的球保留窗（1.x）与窗帧；(d)每段起点窗帧为0、对为excluded，每段与没有窗的单盘逐位相同，24段都与窗重叠|(a)任一段起点跨球帧数>0，或任一段与μ=0不逐位相同；(b)移除后任一段有帧；(c)没有窗帧或出现非窗帧；(d)任一段起点有窗帧、任一段有帧或与单盘不逐位相同|(a)跨球帧0，逐位相同，对照2帧；(b)移除前地面帧1、移除后0；(c)12段共48帧，末态6个窗帧；(d)窗帧0，逐位相同，重叠24段|RX1、RX2、RX15|
|W63|(a)两盘重叠200mm²静止，A由back回到normal；(b)W67的C9序列：两盘各以0.2m/s相向，A在第2、8、11、13帧依次改为front、normal、back、normal，按1/960s分段|(a)加入前每段无帧、E_sep>0、与μ=0逐位相同；加入与μ=0同一段，记E_AB(x0)，separationRelease=0，有帧当且仅当E_AB(x0)>0；此后无E_sep；(b)对处于deferred的每一段都没有摩擦帧|(a)任一条不成立；(b)任一延迟段有摩擦帧，或延迟段少于16、已加入段没有帧|(a)延迟24段，E_sep最大3.70e-4J，第24段加入时E_AB(x0)=0；(b)延迟142段、有帧的已加入段13|RX3|
|W64|圆盘（r=20mm，零重力，阻力1e-2）静置在以0.05m/s移动的窗上方0.5h，第1帧起抓最低顶点（或移动锚点）压入窗10mm，再以0.1m/s反向拖；1至12帧|8、16、32子步的残差逐级减小，r(16)/r(32)在1.5至2.5之间（一阶），32子步下`handWork`、`handDissipation`、`frictionDissipation`、`frictionInputWork`各自超过残差的10倍|残差不逐级减小，比值出界，或任一行不足残差的10倍|grab残差-1.45e-5、-8.20e-6、-4.33e-6J，比值1.89，四行3.19e-3、3.97e-4、1.32e-3、6.02e-4J；move残差-3.26e-5、-1.77e-5、-9.79e-6J，比值1.81|RX4、RX5|
|W65|round在mole path上以0.2m/s在地面上滑，重力、无阻力、默认窗摩擦，toMax加质量，72段|每段的帧就是已提交x0的帧；有帧的段不少于20，质量增长不少于20%；段后动量减去段起点质量更新后的动量与h·F_fric(x1)之差不超过1e-8（相对μλ之和）|任一段帧数不同，或最坏相对差>1e-8|有帧26段，惯性质量0.0306至0.0526kg，最坏相对差9.9e-10|RX6|
|W66|round气体球（按1.3n_std恢复、开口、零重力、0.05m/s）与其右侧0.5h处的圆盘，默认摩擦|(i)圆盘由back回normal且round得toMax：第一段先延迟再加入并记E_AB(x0)，记已提交速度的质量增长损失，自动打结，建刚加入对在转换后x0的跨球帧；(ii)两种命令次序12段逐位相同；(iii)两者同在normal且接触，圆盘改front且toMax：第一段记-E_AB(x0)，不建帧|任一条不成立|E_AB=9.83e-7J，增长损失8.16e-6J，帧2（跨球2）；排除时记-9.83e-7J，帧0；次序无关|RX7|
|W67|8、16、32子步：(a)C9层级序列（零重力，球间摩擦开着，但唯一的碰撞在记账窗口之前的第1帧，窗口第2至72帧里没有摩擦帧）；(b)mole path上以1m/s滑行的round得toMax；(c)从max关键帧toStandard，各12帧，零重力；(d)方形扇（边长50mm、40个边界顶点、41g）在重力下静置于两个重合的直角窗上（W1在normal层、W2在back层），两窗自t=0起以1mm/s上升，30帧静置后第1帧起上下边长加1μm（切分由40段变41段，重分一次），第2帧方块改到back层（释放W1、加入W2，几何相同所以力不跳），第3帧改回；(e)同(d)，另外两窗自第1帧起以0.1m/s平移，摩擦拖动方块，两次转换都在滑动中；记账窗口1至12帧，含重力功|残差逐级减小；除(d)外r(16)/r(32)在1.5至2.5之间；32子步下(a)的`separationAdmission`与`separationRelease`、(b)的`gasInputWork`与`massAccretionLoss`、(c)的`gasInputWork`与`massOutflowKinetic`、(d)的`releaseEnergy`、`admissionEnergy`、`externalWork`、`resampleEnergy`、(e)的`frictionDissipation`与`frictionInputWork`各自超过残差的10倍；(e)的两个转换段都有摩擦帧|残差不逐级减小，比值出界，任一行不足残差的10倍，或(e)的转换段没有摩擦帧|(a)-8.76e-5、-4.69e-5、-2.45e-5J，比值1.92，两行2.14e-3与-1.14e-3J；(b)-5.75e-4、-4.13e-4、-2.53e-4J，比值1.63，两行0.161与6.40e-3J；(c)-2.95e-7、-1.57e-7、-9.02e-8J，比值1.74，两行2.88e-5与-5.10e-4J；(d)-7.64e-10、-6.81e-10、-6.12e-10J，比值1.11，四行-1.82e-7、1.82e-7、4.02e-5、9.73e-9J；(e)-1.04e-5、-4.31e-6、-2.17e-6J，比值1.99，两行1.87e-4与4.10e-4J，转换段2个有摩擦帧|RX8至RX14、RX16、RX17|

本次对`1700be2`的两处加强（`bd1396f`）：W62原来只在第一段之前查一次跨球帧，重叠200mm²的两盘此时没有顶点落在屏障带内，RX1（球对循环去掉加入判断）在后面某段建出跨岛的帧，由World的前置条件「a friction frame joins bodies of different islands」直接崩溃，日志里没有FAIL行，run-math的命名门判据判不了；现改为每段步前查段起点的帧，RX1在第15段FAIL。W63原来的夹具在延迟期间没有顶点进入屏障带，RX3（球对判断由「已加入」改为「过滤成立」）使它照常通过、只使W67的残差变红；现加(b)，用顶点扫过对方边界的C9序列逐段检查，RX3在第82段FAIL。

## 红控登记

`math/red-registry.tsv`每行一个红控：新编号、原轨、原编号、故障、预定变红的门、故障描述来源、diff重生方式。命名：R1至R110保持P3-B的原号；P3-A的20个摩擦红控保留原名RF1至RF4、RF6与RA7至RA21（RF5是FD5的动态红控，diff在P3-A的`dynamic/red-RF5b.diff`，不在数学登记表里）；P3-C1的R111至R135改名为RC1至RC25，P3-D1的R111至R150改名为RD1至RD40（两轨原编号冲突）；本批组合门的红控为RX1至RX17（RX11至RX17为审查修复所加）。共212个。

预定变红的门：R1至R91取P3-B与P3-A两轨全量日志中都变红的门的交集，R92至R110取P3-B的`run-math.sh`，RF与RA取P3-A的README表，RC与RD取两轨各自的`run-math.sh`，RX为本批。

diff重生：`math/regen.sh`调用`math/tools/regen.py`，把每个红控的各来源版本（R1至R110有P3-B、P3-A、P3-C1、P3-D1四个版本，其余一个）以`patch -F0`应用到集成后的源码，重新`diff -u`，并用脚本核对新diff的增删行与来源版本逐行相同；上下文变化、`-F0`应用不上的，按删除行在集成文件中唯一定位每个改动组，改动行仍取来源版本；两处需要手工重锚（`tools/manual/`），RX1至RX17由`tools/manual/RX*.py`写出。结果在`math/regen-status.log`：

- 上下文匹配186个（有多个来源版本的，各版本给出同一diff）。
- 按删除行重锚7个：R65（P3-D1版本）、RA12、RA14、RA17、RA21、RD22（P3-D1 R132）、RD33（P3-D1 R143），上下文因合并变化，改动行与来源逐行相同。
- 手工重锚2个：RA16（跨球只建A→B，`b > a`）的改动行在集成后多了本批的加入判断`pairFilter.bodyAdmitted[a][b]`，故障不变；RC24（P3-C1 R134，段起点转换移到seed之后）原diff是纯插入组，没有删除行可定位，手工把两行转换移到seed之后、摩擦帧之前。
- 本批新增17个（RX1至RX10为集成时所加，RX11至RX17为审查修复所加）。

本次重跑`regen.sh`，205个diff与登记表与WIP逐字节相同；`bd1396f`改了`WorldTests.swift`之后再跑一次，也不变（动到`WorldTests.swift`的只有RF6，在W54）。审查修复改了`WorldTests.swift`的W62、W64、W67与统一账本的辅助函数之后再跑一次，原有205个diff与登记表原有各行逐字节不变，只新增RX11至RX17的7个diff与7行。

`math/run-math.sh`：先跑绿门（两种后端KernelTests、四份WorldTests、P3-M接触单元门12/12），再按登记表并行跑红控（默认`xargs -P 4`，`JOBS`可改）。每个红控把diff打到源码副本上编译、跑全量WorldTests（Accelerate单线程），判据不看退出码：日志里至少有一个FAIL，且登记表中每个预定的门都有「FAIL <门> 」行，否则记CHECK FAILED。`RED_LIST="RX1 RC3"`只跑列出的红控，`SKIP_GREEN=1`跳过绿门。

单独编译验证（只做新组合门的红控与重锚的红控，各一次，`SKIP_GREEN=1`、`WORLD_TESTS_ONLY`取这些红控预定门的并集W45 W52 W53 W55 W61 C2 GS7 GS16 W62至W67）：RX1至RX10、7个按删除行重锚的与2个手工重锚的，共19个全部ok，汇总在`math/selfcheck-named-gates.log`（只跑命名门的日志没有留在仓库里，全量日志由编排者的全量运行生成）。其中RX1与RX7在命名门FAIL之后进程崩溃（Trace/BPT trap；RX1的崩溃在加强前的W62中以-Onone构建确认是岛前置条件，加强后崩在W63，RX7没有另查），后面的门不再运行，命名门的FAIL行仍在，判据成立。另以`RED_LIST="RX6"`跑了一个全量WorldTests的红控：97/101，变红的是GS13、GS15、W65、W67，预定的W65在内，status为ok（日志`math/red-RX6.log`；编译约2分钟、全量WorldTests约66秒，与其它轨并发）。

绿门（`math/run-math.sh`，`RED_LIST="RX6"`，在与`bd1396f`逐字节相同的工作区上）：两种后端KernelTests 59/59，日志与`phase3-p3b-grab-2026-09-24/math`逐字相同；四份WorldTests 101/101；`math/compare-green.py`按门比对确定性哈希的两份日志（`math/compare-green.log`）：W1至W51与G1至G9共60个门与P3-B逐行相同，W52至W61共10个门与P3-A相同，C门9个与P3-C1相同，GS门16个与P3-D1相同，只有W62至W67是新增的；非确定性哈希的两份与确定性哈希的两份只差W2旧实现对照行；P3-M接触单元门12/12，日志与P3-B逐字相同。W62的加强只加了检查，输出行不变；W63的输出行在原有内容之后追加了(b)的读数。

全量红控由编排者重跑，命令（任务标识P3-INTEG-ACD-RED，按每个红控约3至3.5分钟、4路并行估计约2.5至3小时，超过1小时，交需求方在本机运行）：

`cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-integ-p3acd-2026-09-24 && M=data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-acd-2026-09-24/math && (echo "P3-INTEG-ACD-RED commit $(git rev-parse --short HEAD) start $(date '+%F %T')"; bash $M/run-math.sh; echo "P3-INTEG-ACD-RED end $(date '+%F %T')") 2>&1 | tee $M/run-math-full-$(date +%Y%m%d-%H%M).log`

每个红控的日志`math/red-<编号>.log`在跑完时写盘，status行逐个输出，中断后可用`SKIP_GREEN=1 RED_LIST=...`补跑余下的。

## 动态

`dynamics/run-integration-dynamics.sh`（任务`P3-INTEG-ACD`，`SOURCE_COMMIT=1700be2`，其`Kernel.swift`、`World.swift`、`WorldGas.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`与`bd1396f`逐字节相同）。runner`IntegrationDynamicsMain.swift`是P3-B的`HandDynamicsMain.swift`加摩擦参数、统一账本读数（每条记录的`ledgerInput`、`ledgerDissipation`、重力功、动能、存储能与累计残差及各行累计）与组合模式；资产、手系数、1/240s每步一段与P3-B相同。默认摩擦按Q13：球间滑块80即μ=1.0，窗与地面60即μ=0.375。每条ndjson表头记该提交、任务号与开始时间（UTC），逐段增量写盘；`<run>-f0`为同一场景μ=0的基线。P3-B的`analyze-hand-dynamics.py`在本目录上写`hand-dynamics-summary.json`（GD2窗口与判据与P3-B相同），`analyze-integration.py`写`integration-summary.json`（账本、摩擦、组合读数）。三条默认摩擦的运行连编译2分13秒，每段CPU均值11至14ms（与其它轨并发，只作量级）。

抽查（`dynamics/spot-check-tracks.sh`，`dynamics/compare-results.py`逐行逐键比较，只跳过提交号、任务号、开始时间与CPU计时字段，浮点按JSON文本逐位比较；结果`dynamics/spot-check.log`）：

|轨|运行|比较|结果|
|---|---|---|---|
|P3-A|carry-w60（FD1，默认摩擦）|P3-A的`FrictionMain.swift`在集成源码上重跑，对`phase3-p3a-friction-2026-09-24/dynamic/results-carry-w60.ndjson`|301行17427个值，0不同|
|P3-C1|exclude-rejoin|P3-C1的`LayerDynamicsMain.swift`重跑，对其`results-exclude-rejoin.ndjson`|242行9825个值，0不同|
|P3-D1|grab（充气中被抓着移动）|P3-D1的`GasDynamicsMain.swift`重跑，对其`results-grab.ndjson`|361行16572个值，0不同|
|P3-B|wall-round-normal-f0、ball-f0|本批runner在μ=0下，对P3-B的`results-wall-round-normal.ndjson`、`results-ball.ndjson`的共有键|537行32214个值、1579行116786个值，0不同|

最后一行同时说明本批runner在μ=0时就是P3-B的runner（新增的只有摩擦与账本字段）。

贴墙保持wall-round-normal（GD4、GD2），默认摩擦对μ=0：

|量|μ=0（P3-B）|默认摩擦|
|---|---|---|
|保持段顶点20Hz以上占比最大/中位|1.72e-4 / 4.18e-5|2.40e-4 / 4.96e-5|
|相邻子步反转最多/中位（次/s）|3.98 / 3.31|3.98 / 1.33|
|手力20Hz以上占比|1.47e-6|1.13e-4|
|保持段弹簧力（N）|1.111至1.115|1.113至1.116|
|松手后质心vx（m/s）|-0.0633|-0.0610|
|每段摩擦帧最多|0|17|

GD2判据在贴墙保持下的结论不变：占比与手力都远低于5%，但最大反转仍为3.98次/s，按反转判据不成立；中位反转由3.3降到1.3次/s。0交叉0反向0拆分，最小窗间隙6.1e-6m。

贴球拖ball（GD7、GD2），默认摩擦对μ=0（ball-f0与P3-B逐值相同）：

|量|μ=0（P3-B）|默认摩擦|
|---|---|---|
|接触段（s）|4.92至5.17|4.80至4.90|
|接触法向竖直分量最小|0.94|0.94|
|接触期间B减A质心水平差（mm）|-22到+25|-30到-11|
|接触中手力最小（N）|0.0045|0.027|
|接触中A的位移（mm）|10.4|4.6|
|全程A的水平位移（mm）|90.7|-0.9|
|拖动中B的转角（°）|-17.9至2.1|-17.2至2.1|
|全拖动窗口顶点占比最大/中位|14.4% / 4.5%|6.2% / 4.6%|
|接近段占比最大、反转最多|1.9%、0.54|1.7%、0.55|
|接触段占比最大、反转最多、手力占比|2.3%、0、1.5e-3|0.49%、9.6、5.3e-3|
|接触前后0.6s窗口占比最大、反转最多|12.2%、1.33|5.2%、3.31|

GD7：带默认摩擦B仍从A的上表面拖过（接触法向朝上，末态B在A右侧0.42m），A基本不动（地面摩擦把A留在原地，μ=0时A被推10mm后一直滑行共91mm），没有看到A被带着滚动。接触只有0.1s，比μ=0短，接触结束时B的质心仍在A质心左侧11mm，接触中手力最小0.027N，B压在A上的重量比μ=0少。GD2判据在贴球拖下仍不成立：全拖动窗口的顶点高频占比由14.4%降到6.2%，仍高于5%；接触段的反转为9.6次/s，这一窗口只有0.1s（25个样本），相当于接触中一次反号，接触段的占比0.49%与手力占比都成立。0交叉0反向0拆分，最小球间隙7.5e-6m、地面间隙8.7e-6m。

组合场景combo：两只round normal放在地面上（A先在μ=0下独自静置6s，与P3-B的ball相同；B为同一静置态左移，两者间隙50mm），默认摩擦；B注册为气体球，t=0起按住充气（P3-D1速率输入inflateHold +1），同时抓B顶部外环顶点，光标以0.3m/s沿+x移动90mm（间隙闭合后再多40mm，0.3s），保持0.5s，t=0.8s松手并结束按住，再跑1s。

|量|读数|
|---|---|
|完成与拆分|432段全部完成，0拆分|
|交叉、反向|0、0|
|最小球间隙、地面间隙|7.3e-6m、8.4e-6m|
|接触段（s）|0.625至0.713（保持中）、0.817至0.950（松手后）；首次接触法向(-0.85, 0.53)，在A的左上侧|
|松手时球间距|0.89mm|
|松手后球间距|0.2s 0.79mm，0.6s 18.5mm，1.0s 42.0mm|
|气量n（mol）|0.65001（开始），0.66763（松手，+2.7%），此后回到n_std 0.64992（约1.3s时）|
|惯性质量（kg）|0.03065至0.03141|
|重量与惯性比|0.1150至0.1170|
|手力：弹簧最大、阻尼最大（N）|0.148、0.246|
|保持段弹簧力（N）|0.034至0.053，均值(0.0084, 0.0416)|
|跟随误差最大|7.2mm|
|B的位移、转角|+40.7mm；-19.6°至13.8°|
|A的位移|-1.3mm、-0.8mm|
|摩擦耗散（J）|拖动与保持1.68e-4（其中保持段1.56e-4），松手后4.7e-5，每段最小5.6e-13（非负）|

账本各行（全程累计，J）：`handWork` 2.316e-3，`handDissipation` 1.041e-3，`materialDissipation` 6.51e-4，`frictionDissipation` 2.15e-4，`dragDissipation` 9.16e-5，`gasInputWork` 2.54e-5，`massAccretionLoss` 8.89e-6，`massOutflowKinetic` -1.12e-6。累计残差（含重力功）-9.14e-4J，μ=0同一场景（combo-f0）-9.26e-4J。

这一场景的「压住」很弱：B被抓在顶点，光标越过闭合点40mm后，B绕接触点倾斜让顶点跟上目标，保持段弹簧力只比B的有效重量（0.035N）大一点，而不是被A挡住的k乘40mm（约0.8N）；接触在保持中断开了一次，松手后B回摆再接触一次，然后离开。气量在按住期间每0.5s加一个单次体积的速率上涨，结束按住后回到标准气量，这是默认气体设置的行为，与P3-D1相同，本批没有另行核对。

账本残差：三条默认摩擦的场景累计残差ball -7.99e-4J、wall -2.402e-3J、combo -9.14e-4J，μ=0基线分别为-7.76e-4、-2.404e-3、-9.26e-4J，加摩擦前后相差不超过3%；残差与μ=0同量级同号，是1/240s每步一段隐式Euler的数值耗散。这一比对只对wall与combo有分辨率：两者加摩擦前后的残差差1.5e-6J与1.24e-5J，分别是各自`frictionDissipation`（3.16e-5J、2.15e-4J）的约5%与6%，漏记整份摩擦耗散会看得出来；ball的残差差2.29e-5J大于它的`frictionDissipation` 8.61e-6J，漏记也分辨不出，对ball不作结论。另外有摩擦与μ=0的轨迹不同（combo中A的x位移-1.3mm对71.9mm），残差差里混有轨迹差异。账本闭合的依据是W64与W67的子步收敛，不是这一比对。残差占各行绝对值之和的比例为wall 4.5%、ball 9.7%、combo 21%，这是一子步一段的动态设置，不是账本定义的误差。

## 限制

- 全量红控（212个，每个一次全量WorldTests）没有跑，由编排者用上面的命令重跑；本批只对RX1至RX17与9个重锚的红控做了命名门的单独编译验证，并对RX6、RX15各跑了一次全量。R1至R110、RF、RA、RC、RD中上下文匹配的186个只核对了diff能以`-F0`应用且增删行与来源相同，没有在集成源码上重新确认变红；R1至R91的预定门取两轨日志的交集，集成后是否还有门由红变绿要以全量运行为准。
- 组合门都是数学门或短动态门，夹具为圆盘、round与零重力或地面，其它形状、窗口与多球组合没有测。W63(b)与W62(a)能否抓到对应故障依赖顶点在段起点落入屏障带，本批夹具里确实发生（RX1、RX3变红），换夹具不保证。
- W62查跨球帧、地面帧、移除中的球与窗（保留，1.x）和另一层级的窗（排除，(d)）；折线（`obstacles`）的对只在移除时排除，本批没有测移除中的球与折线。
- 动态只有贴墙、贴球与组合三条带默认摩擦，GD2贴墙的反转判据与贴球的占比判据在默认摩擦下仍不成立，本批没有改动力学或判据，只报告变化。ball与combo的A都在μ=0下预静置（与P3-B相同），场景开始时才有摩擦。
- combo的按压只是B绕接触点倾斜时的轻压，不代表硬压；抓点、压入深度与充气速率只测了这一组。CPU计时与其它轨并发，只作量级。
- W67(d)的残差是重分瞬间刚性屏障的瞬态，8、16、32子步只从-7.64e-10J缓慢降到-6.12e-10J（比值1.11），不在一阶区间，所以(d)只要求逐级减小与各行超过残差10倍，不查比值；它对未记账项的分辨率由最小的一行`resampleEnergy`（9.73e-9J）的十分之一给出，约为残差的量级。(d)、(e)的夹具只有方形扇与直角窗，释放与加入借重合的两层窗做到「力不跳」，别的转换（球对、地面、会跳的力）的释放能与加入能在W63、W66里只核对了字段，没有进残差。
- 一阶比值判据能分辨的是几乎不随子步变化的未记账项：r(16)=2r(32)时，同号的这类项超过约|r(32)|、异号的超过约0.3|r(32)|就会使r(16)/r(32)出界；小于这个量级的未记账项分辨不出。比值只看16与32子步，toMax在8与16子步之间的比值是1.39，还没有进入一阶区间。

## 审查与修复

独立审查与对抗核验确认的问题逐条处理如下，定向验证见各条；全量红控仍由编排者重跑。

|编号|问题|处理|验证|
|---|---|---|---|
|G1、R1（major）|`ledgerInput`里`admissionEnergy`、`releaseEnergy`、`externalWork`、`resampleEnergy`四行在W64、W67的夹具中为0或远小于残差，删去任一行全部门仍绿；README「所有账本行进同一残差定义」的说法不成立|W67新增(d)：方形扇在重力下静置于两个重合、分属normal与back层的上升直角窗上，第1帧重分一次，第2、3帧改层级再改回，释放一窗、加入另一窗时几何相同所以力不跳，四行都超过残差10倍（最小的`resampleEnergy` 9.73e-9J对残差6.12e-10J）；`unifiedLedgerRun`加重力功（常质量，只用于没有气体的World）；新增红控RX11至RX14各删一行；README改为逐行写明由哪个夹具覆盖、哪些行没有删行红控|RX11至RX14只跑W62至W67各自使W67变红（`math/selfcheck-named-gates.log`）|
|G2（minor）|W67(a)标称「带默认球间摩擦」，但记账窗口第2至72帧没有摩擦帧，摩擦与层级转换同段没有进同一残差|W67新增(e)：同(d)，两窗自第1帧起以0.1m/s平移，摩擦拖动方块，两次转换都在滑动中，要求`frictionDissipation`、`frictionInputWork`超过残差10倍且两个转换段都有摩擦帧；(a)的注释与门表改为写明窗口内没有摩擦帧；新增红控RX16（有转换的段不记`frictionDissipation`）|RX16使W67变红|
|R2（major）|排除的（窗在另一层级）球与窗对也建帧这一故障没有门能抓到，全量WorldTests仍101/101|W62新增(d)：back层圆盘以0.3m/s穿过normal层的窗，默认摩擦，24段每段起点窗帧为0、对为excluded、与没有窗的单盘逐位相同；新增红控RX15（窗与折线循环也为排除的对建帧，即核验中的MF）|RX15只跑W62至W67使W62变红；另以`RED_LIST="RX15"`跑了一次全量WorldTests（`math/red-RX15.log`）|
|R3（minor）|收敛判据只要求残差减小，与残差同号、同量级且几乎不随子步变化的未记账项能通过|`expectUnifiedClosure`改为8、16、32三级：残差逐级减小，且r(16)/r(32)在1.5至2.5之间（一阶），W67(d)是刚性瞬态、只查逐级减小（见「限制」）；matter各行改为对32子步的残差取10倍。toMax在16与32子步之间的比值为1.63，在区间内。新增红控RX17（耗散行删去`dragDissipation`，(a)中该行5.5e-5J，约为残差的2倍）：按各夹具的读数推算，旧判据下(a)照常通过、只有(b)、(c)因10倍要求变红，新判据下(a)的r(16)/r(32)降到1.28而出界|RX17使W67变红，FAIL行为(a)的比值出界|
|R4（minor）|「加摩擦前后残差相差不超过3%」推不出ball没有未记账的能量：ball的残差差大于其摩擦耗散，且两次轨迹不同|「动态」一节改为只对wall与combo下结论（分辨率约5%与6%），写明ball分辨不出、轨迹差异混在残差差里，账本闭合以W64、W67为准|文字修改，数字取自`dynamics/integration-summary.json`|

修复只改了`WorldTests.swift`（W62、W64、W67、`unifiedLedgerRun`与`expectUnifiedClosure`）、红控登记与本README；`World.swift`与其它源码没有改动。W67的运行时间由约3秒增加到约15秒（三级子步与(d)、(e)的30帧静置）。

## 全量红控（编排者，任务P3-INTEG-ACD-RED）

编排者在`479169a`上运行`math/run-math.sh`（2026-09-24 21:04:46至23:41:20，日志`math/run-math-full-20260924-2104.log`，各红控日志`math/red-*.log`）：两种后端KernelTests 59/59；四份WorldTests（Accelerate、portable及各自的确定性哈希）101/101；P3-M接触数学12/12。212个红控中210个按登记的门变红，另两个的判读如下。

- RX7（摩擦帧在段起点层级转换之前构造）：W62先FAIL（(b)移除中的球建了地面帧），随后World的前置条件使进程崩溃，登记的W66没有机会运行。故障被检出，登记表的预定门应改为W62。
- RX16（有对的转换的段不记`frictionDissipation`）：WorldTests 101/101，没有检出，是W67(e)的测试缺口。该故障使(e)在32子步的残差由-2.17e-6J变为-5.97e-6J，但漏记量随子步一阶缩小，r(16)/r(32)为1.97仍在1.5至2.5内，`frictionDissipation`仍超过残差10倍。审查修复时「RX16使W67变红」的定向验证与全量结果不符。补法：W67(e)加逐段核对，按冻结的摩擦帧与本段位移独立重算每段摩擦耗散，与账本行比到1e-9，并确认RX16变红。

这两处在边界阻力合入集成分支的轨（`claude/v2-integ-bfd-2026-09-24`）中修复，由其全量红控验证；代码本身无误（两位审查者逐行核对账本定义无漏行、无重复）。
