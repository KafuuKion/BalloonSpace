# 第三阶段集成：边界阻力并入P3-A、P3-C1、P3-D1

日期2026-09-24至25，Claude Opus 5.5，worktree分支`claude/v2-integ-bfd-2026-09-24`，任务标识`P3-INTEG-BFD`。基点是集成分支`claude/v2-integ-p3acd-2026-09-24`的头`479169a`（main加P3-A摩擦、P3-C1层级与延迟加入、P3-D1单气室气体，证据`phase3-integration-acd-2026-09-24/README.md`，下称ACD），合入边界阻力实施轨`claude/v2-bfd-impl-2026-09-24`的头`62b0282`（基点main `9770cc8`，含P3-B，不含P3-A、P3-C1、P3-D1；设计`docs/handoff/v2-boundary-drag-design-2026-09-24.md`含增补A；证据`boundary-drag-impl-2026-09-24/README.md`，下称BFD）。所有运行都是离屏单线程数值跑数（`VECLIB_MAXIMUM_THREADS=1`），没有启动App，没有截屏，也没有调用浏览器。结论只限下文列出的门、夹具与场景。

结论摘要：

- 合并`4a4365d`：冲突只在`World.swift`与`WorldTests.swift`，一律两侧并存，`Kernel.swift`自动合并。统一账本`ledgerInput`与`ledgerDissipation`不需要改公式：BFD的三次项、线性项与`D_ω`在`dragDissipation`里（每项一次），朝向保持的开关能量与目标功在`handWork`、阻尼在`handDissipation`，`E_OH`在`storedEnergy`里，没有重复也没有漏（见「统一账本」）。
- 可比性`be46d39`：ACD的W52至W67、C门与GS门共41处World构造显式固定为`.decision270`（BFD分支对W行与G行的同一做法）。之后确定性哈希下ACD的101个门与`479169a`逐行相同，BFD的82个门与`62b0282`逐行相同，两后端都是（ACD的portable确定性哈希日志停在`d22b81e`，其中W62、W64、W67改与`479169a`的portable日志比，见「可比性」）。KernelTests两后端59/59与P3-M 12/12的日志与两个分支逐字相同。
- 组合语义`4c5cd82`：World新增`setBoundaryDrag`（运行中改阻力参数，下一段起点生效），气体的`storedBodyPotential`按设计5.4改为`includeDrag:false`（数值逐位不变），统一账本的注释写明各行的新成分；新增组合门W68至W72，WorldTests共128门，四份128/128。
- 读数：地面滚动时`D_ω`与线性项带来的附加减速率为0.093至0.136/s，与刚体滚动估计`k_ω I/(I+MR²)=0.110/s`相符，球照常滚动（`|ω|R/v`为1.000至1.002）；充气中账本的drag行对用更新后质量的独立值6.5e-16，动量2.4e-11，Newton目标在收敛点的力矩平衡残差9.9e-6（阻力按更新后质量独立重算，只在求解侧用旧质量的`RY10`为0.47），即求解与账本两侧的`D_ω`都按更新后质量归一；层级与延迟对下drag行对独立值1.2e-15；朝向保持加摩擦加手的统一账本一阶收敛（比值1.85与1.80）。
- 红控`6054311`：共271个，即R1至R110、RF、RA、RC1至RC25、RD1至RD40、RX1至RX17（沿用ACD），RB1至RB49（BFD的R111至R159），RY1至RY10（本批组合门，RY10为审查修复时新增）。全部重生到合并后的源码：245个上下文匹配，15个按改动行重锚，RB6手工重生。RY1至RY10与20个重锚、手工重生或换源的红控单独编译、只跑命名门，全部变红。全量红控没有跑，由编排者运行（命令见文末，估计4至5小时）。
- 审查与修复：独立审查确认的3条（I1至I3）都已处理，见「审查与修复」。
- 动态`ed7b3ed`：在合并源码上，BFD的BD12（`spin-move-round-1.0__def`）631行45389个值、ACD的GD7 ball在`φ_f=0`下1579行154660个值，都与原分支逐值相同。BFD开时ball的读数见「动态」。
- 合并后补做（2026-09-25，分支`claude/v2-integ-bfd-fix-2026-09-25`，见同名一节）：W67(e)加逐段独立核对，RX16由此变红；RX7的预定门改为W62；朝向保持在段起点的气体变质量更新之后按新质量重定基（编排者裁决19），新增门W73与红控RY11、RY12；wall与combo在World默认下复跑，仍0交叉、0拆分。WorldTests共129门，红控共273个。

## 合并与冲突

`git merge --no-ff --no-commit claude/v2-bfd-impl-2026-09-24`，冲突一律按「两侧并存、各自语义不变」解决，结果为合并提交`4a4365d`。

|文件|位置|处理|
|---|---|---|
|`World.swift`|`WorldConfiguration`字段|ACD的摩擦三项（`balloonFriction`、`windowFriction`、`frictionCreepSpeed`）在前，BFD的`handRotation`在后；BFD的`boundaryDrag`在结构体开头，自动合并。其后是BFD新增的`BoundaryDragConfiguration`|
|`World.swift`|`WorldSegmentDiagnostic`|ACD的摩擦、层级转换、分离势与`gas`字段在前，BFD的`orientationReadings`在后|
|`World.swift`|`WorldFrozenSegment`与失败现场|ACD的`inputPairFilter`、`inputMoles`在前，BFD的`inputOrientations`在后，`advanceSegment`的`failure`闭包同样三行并存|
|`World.swift`|`World.init`|`HandInputs`取BFD带`rotation:`参数的构造，其后保留ACD的`pairFilter`初始化|
|`World.swift`|`assemble`参数|两侧参数合为`external`、`friction: [FrictionRow] = []`、`includeDrag: Bool = true`，调用处不变（求解的调用带`friction`，账本与储能的保守装配带`includeDrag:false`）|
|`WorldTests.swift`|文件头、测试代码与门表|门表按W1至W51、G1至G9、W52至W61、C、GS、W62至W67、BM排列；测试代码两侧并存，W67函数末尾补回冲突块截断的右括号|

合并后直接编译通过。此时WorldTests 122/123：确定性哈希下BM门与BFD逐行相同，ACD门中W56、W61、C9、GS1b、GS5、GS8、GS12、GS13、W64、W67共10门读数变化，W56失败。原因都是World默认`formDragShare=1`：这些门的球带空气阻力，默认构造下BFD开着。W56失败是因为它的基准`perfScenario()`在P3-B部分，BFD分支已固定为`.decision270`，而W56自身的`WorldConfiguration()`仍是默认，两边阻力不同。这不是物理问题，固定之后逐位相同（见下节）。

### 装配顺序

`World.assemble`的一个岛系统按下列顺序累加。

1. 每只球的Kernel部分（`makeGlobalEnergySystem`）：惯性、材料与271、面积行、自接触、270逐粒子阻力，然后是BFD外环端点（梯度与块进K0，`dragOffDiagonal`用`+=`），最后是`D_ω`（`k_ω h≤0.02`时只进`baseGradient`，否则一条稠密行）。
2. 已加入的球对（`pairFilter.bodyAdmitted`），已加入的外部几何，已加入的地面。
3. 手项：抓取与移动的弹簧和相对阻尼，然后是朝向保持（`addHandTerms`末尾的`addOrientationTerms`）。
4. 延迟对的分离势`E_sep`。
5. 摩擦行。

理由如下。BFD与`D_ω`是每只球自己的耗散势，与270同样冻结在段起点，所以放在Kernel里，跟在270之后（BFD分支的位置）。朝向保持属于手输入，是BFD分支放在`addHandTerms`里的，与手的弹簧共用同一组锁定输入。3、4、5沿用ACD的「手项、分离势、摩擦」：摩擦行用冻结的帧，`frictionDirection`要用到装配好的整个系统，所以放在最后。顺序只影响浮点求和的比特。关掉一侧功能时，合并结果与该侧分支逐位相同，由下节的逐行比对给出。

### 段起点顺序

`World.advanceSegment`在一段开始时依次做下列各步。

1. 气体输入与变质量更新（`prepareGasPiece`、`applyGasMassUpdate`：按动量守恒缩放质量与速度）。
2. 端点充盈与抓取目标、充盈参考。
3. 取`x0`，然后`prepareHandPiece`：手锚点与阻尼数据冻结，接着`prepareOrientation`（保持的质量与第1步更新后的质量不同时按新质量重定基，`κ(x0)<0.98`时重定基，冻结`z(x0)`与目标步；按新质量重定基是合并后补做加入的）。
4. 外部几何帧与对的转换`advancePairStates`（层级与移除命令在此生效）。
5. 窗重分的跳变`resampleEnergy`。
6. 惯性目标`y`（用更新后的质量与速度）。
7. seed。
8. 在`x0`冻结摩擦帧。
9. 求解。Kernel在`x0`冻结BFD的外环边长与外法向，以及`D_ω`的`c0`、`I0`与`g`。`D_ω`用第1步更新后的质量，参数取最后一次`setBoundaryDrag`（或World构造时的`boundaryDrag`）的值。

理由如下。`D_ω`按`I(x0)`归一，这个惯性矩必须用本段的质量，也就是第1步之后的质量，否则质量变化的段上阻尼率不是`k_ω`。求解与账本两侧分别由W69的两条判据核对：(a)只核对账本的drag行（在求解器自己给出的`x1`上用更新后质量独立重算），`RY3`把两侧的质量都冻结在World构造时，(a)变红；(b)的力矩平衡核对Newton目标，`RY10`只把求解侧冻结在World构造时的质量，(a)仍绿而(b)变红（审查I1）。朝向保持只依赖`x0`、手输入与第1步更新后的质量，与对的转换无关：合并时它的权重与系数只在按下或重定基时取当时的质量，合并后补做改为每段在第1步之后按更新后的质量重定基（见「合并后补做（2026-09-25）」）。所以放在`prepareHandPiece`里，即BFD分支的位置，排在ACD的对的转换之前。所有命令（`setLayer`、`setRemoving`、气体命令、`beginHand`、`setHandRotation`、`setBoundaryDrag`）都只改已提交状态上的待办或参数，在下一段起点按上面的固定顺序生效，所以同一帧内的命令次序不影响结果（W66、W72）。

### 统一账本

`ledgerInput`与`ledgerDissipation`的15行公式不变。合并后各行含义如下，每项只记一次。

- `dragDissipation`：`segmentLedger`对每只球记270的`∇D·Δx`，再加`formDragEvaluation`的`∇D(x1;x0)·Δx`，即BFD三次项、线性项与`D_ω`之和（设计5.7）。`material = total - drag`，所以这几项不会再落进material。
- `handWork`：P3-B的手功，再加`orientationRecord`的朝向保持开关能量`E_OH(x0;后)-E_OH(x0;前)`与目标功`(τ_spring+τ_damp)(x1)·Δθ_g`。
- `handDissipation`：P3-B的相对阻尼，再加朝向保持的阻尼`-τ_damp(x1)·(∇θ(x1)·Δx-Δθ_g)`。
- `Π=storedEnergy`：以`includeDrag:false`装配，含`E_grab`、`E_OH`与`E_sep`，不含任何阻力项。账本的保守装配同样用`includeDrag:false`。朝向保持的阻尼在耗散装配与保守装配里都出现（冻结的`z(x0)`与`substepStart`无关），差分时抵消，所以不进material。

注释已写进`World.swift`。W69、W70、W71分别在气体、层级与手加摩擦三种组合下核对这些行闭合。另外，`RX17`（耗散行删去`dragDissipation`）使W69、W70、W71变红，`RX4`、`RX5`使W71变红（`math/selfcheck-named-gates.log`末段）。

## 可比性

`be46d39`把ACD测试段（W52至W61、C门、GS门、W62至W67）里的World构造全部显式固定为`boundaryDrag: .decision270`：`WorldConfiguration()`改为`WorldConfiguration(boundaryDrag: .decision270)`，其余`WorldConfiguration(...)`在参数表前加这一项，没有`configuration:`的`World(bodies:)`补上它，共41处，包括`withFriction`与`gasWorld`的默认参数。W1至W51与G1至G9已由BFD分支固定，BM门不动。

比对由`math/compare-green.py`完成（`math/compare-green.log`）：

|日志|对照|结果|
|---|---|---|
|`green-dh.log`（Accelerate单线程，确定性哈希）|ACD `479169a`的`green-dh.log`|101个门逐行相同|
|同上|BFD `62b0282`的`green-dh.log`|82个门逐行相同|
|`green-portable-dh.log`|ACD的`green-portable-dh.log`|98个门逐行相同（W62、W64、W67除外，见下）|
|同上|ACD `479169a`的`green-portable.log`，只取W62、W64、W67|3个门逐行相同|
|同上|BFD的`green-portable-dh.log`|82个门逐行相同|

ACD的`green-portable-dh.log`是`d22b81e`时的输出。其README写明「portable确定性哈希一份未跑完」，之后的审查修复改了W62、W64、W67，所以这三门改与同一提交的portable非确定性哈希日志比：这三门的输出行不含哈希，两份日志只差W2旧实现对照行。本批两份非确定性哈希日志与确定性哈希日志也只差W2。

结论：W1至W61、G门、C门、GS门、W62至W67与BM门都与两边逐行相同，没有做不到逐行相同的门。KernelTests两后端（`kernel-tests*.log`）与P3-M接触单元门（`p3m-contact-green.log`）与ACD、BFD的日志逐字相同。

## 组合语义的改动

`4c5cd82`对`World.swift`改了三处，其余都是新门。

1. `World.setBoundaryDrag(_:body:)`：运行中改阻力参数（一只球或全部球）。参数立即写进Kernel，下一段起点冻结BFD帧与`D_ω`时生效。阻力是不储能的耗散势（设计5.4），所以不记开关能量。非法值抛出`KernelInputError.invalidParameters`，任何球都不改；nil为不操作。BFD分支只有构造时的`WorldConfiguration.boundaryDrag`，任务(e)要求命令次序门纳入`setBoundaryDrag`，所以补上这个命令接口，语义与`setHandRotation`相同，都是离散命令。
2. P3-D1的`storedBodyPotential`（气体输入功的储能差分）改为`includeDrag:false`，与设计5.4所列的三处保守装配一致。该处`start=positions`，各阻力项本来就是0，数值逐位不变（全部门与两分支逐行相同）。
3. 统一账本的注释（见上）。

## 组合门

编号接续W67，放在BM21之后。数字取自`math/green.log`（Accelerate单线程），运行时间W68约7s、W69约2.5s、W70约1.3s、W71约1.8s、W72约1.2s。

|门|夹具|预期|失败判据|读数|红控|
|---|---|---|---|---|---|
|W68 BFD与摩擦：地面滚动阻力|P3-D1气体夹具的round（1.x标准惯性质量，270的`C`）在地面上、默认摩擦（地面μ=0.375）、`φ_f=0`下静置0.5s；然后以0.3与1m/s无滑滚动（`v=V+ω⊥r`，`ω=-V/R`，`R`为质心高度）或以1m/s无转动滑行，重力开，1s（120帧、每帧2子步）；三种阻力：`φ_f=0`（只有摩擦与270）、无低速项的BFD、World默认|每条运行末态仍在滚动（`\|ω\|R/v`在0.8至1.2之间，滑行起步的默认不低于270的0.8倍），默认的末速不低于`φ_f=0`的80%；默认相对`φ_f=0`的附加减速率`-ln(v(T)/V)/T`之差不超过`k_ω=0.6/s`（`D_ω`的耗散至多`2k_ω KE_rot≤2k_ω KE`，BFD与线性项替换的是同总量的270）；低速项份额（默认减无低速项的BFD）在刚体滚动估计`k_ω I/(I+MR²)`的0.5至1.5倍之间（上限另加0.05/s给线性项）|任一条不成立|`R`=0.236m，`I/(I+MR²)`=0.183，估计0.110/s。附加减速率（默认减270）：滚动0.3m/s 0.059/s、滚动1m/s 0.137/s、滑行1m/s 0.078/s；低速项份额0.097、0.136、0.093/s；`\|ω\|R/v`为1.002、1.000、1.002；1s行程（默认对270）0.289对0.293m、0.627对0.621m、0.632对0.647m|RY1（`D_ω`系数乘10）、RY2（`D_ω`不进求解）|
|W69 BFD与气体变质量|mole path上的round（零重力，World默认阻力），0.5m/s平移加4rad/s自旋，toMax，每段一子步，72段；(c)为1m/s平移加2rad/s自旋，第1至12帧|(a)每段drag行等于用段起点更新后质量独立求出的270加BFD（`bfdReference`）加`D_ω`（`c0`、`I0=Σm\|x0-c0\|²`、`g=m⊥r0/I0`）之和，相对1e-9，而用更新前质量求出的各段行合计偏离超过1e-6；(b)段后动量减段起点更新后动量等于`h`乘`x1`处阻力的净力，相对`hΣ\|∇D\|`为1e-8，`D_ω`净力为0；Newton目标对`x0`质心`c`的力矩平衡`Σ(x1-c)×(G_c+∇D)`为0，相对`Σ\|x1-c\|\|∇D\|`为1e-3，其中`G_c`是World自己的无阻力装配（`includeDrag:false`：朝更新后质量与速度的惯性目标`y`、材料及其冻结在`x0`的松弛行、面积、自接触）在`x1`处的梯度，`∇D`是用更新后质量独立求出的阻力梯度；(c)8、16、32子步残差逐级减小，`r(16)/r(32)`在1.5至2.5之间，`gasInputWork`与`massAccretionLoss`超过残差10倍|任一条不成立，或质量增长不足20%、`D_ω`在drag行中的份额不足10%|惯性质量0.0306至0.0859kg；`D_ω`份额35%；(a)6.5e-16，更新前质量的行偏离0.54%；(b)2.4e-11，净力5.6e-15，力矩平衡残差9.9e-6（两后端相同，是Newton容差）；(c)残差-4.94e-4、-3.75e-4、-2.34e-4J，比值1.60，`gasInputWork` 0.161J，`massAccretionLoss` 6.27e-3J，`dragDissipation` 2.19e-3J（登记）|RY3（`D_ω`用World构造时的质量，求解与账本两侧）、RY4（`D_ω`力臂相对原点）、RY10（只有求解侧用World构造时的质量）|
|W70 BFD与层级、延迟加入|带`C=1e-2`的圆盘（World默认阻力），零重力。(a)A在back层、以5rad/s自旋并以0.3m/s穿过重叠200mm²的B（normal层），24段；(b)W63(b)的C9序列（两盘各0.2m/s相向，A以15rad/s自旋，A依次改front、normal、back、normal），按1/960s分段；(c)W67(a)的闭合，A自旋15rad/s|(a)两盘与各自单独时逐位相同，drag行等于两份单盘drag行之和（相对1e-14）；(b)每段（排除、延迟且E_sep开着、已加入）drag行等于两盘独立值之和（1e-9），延迟段不少于16，三种状态都出现；(c)残差逐级减小、比值在1.5至2.5之间，`separationAdmission`、`separationRelease`与`dragDissipation`超过残差10倍|任一条不成立|(a)逐位相同，和的相对差0；(b)1.2e-15，排除64段、延迟96段、已加入416段，E_sep段95；(c)残差-2.27e-4、-1.18e-4、-6.72e-5J，比值1.76，三行1.76e-3、-9.58e-4、8.23e-4J|RY5（账本BFD与`D_ω`只记第一只球）|
|W71朝向保持与摩擦、手|W64的夹具（圆盘r=20mm，零重力，`C=1e-2`加World默认阻力，默认摩擦），窗改为以(0.05, 0.01)m/s移动，圆盘在手按下时以5rad/s自旋；第1帧起抓顶点（或移动锚点）压入窗10mm，再以0.1m/s反向拖；该输入的旋转设置关闭，第8帧打开（移除朝向保持，记`-E_OH(x0)`）；第1至12帧|8、16、32子步残差逐级减小，`r(16)/r(32)`在1.5至2.5之间；`handWork`、`handDissipation`、`frictionDissipation`、`frictionInputWork`、`externalWork`与朝向保持自身的阻尼耗散（由读数的`-τ_damp`乘每段转角求出）超过残差10倍，移除能`E_OH(x0)`超过5倍；朝向保持在第1至7帧逐段有读数|任一条不成立|grab：残差-5.09e-5、-2.74e-5、-1.48e-5J，比值1.85，五行2.36e-3、9.33e-4、1.81e-4、2.61e-4、2.19e-4J，保持阻尼3.54e-4J，移除能1.33e-4J；move：残差-3.68e-5、-1.97e-5、-1.09e-5J，比值1.80，五行3.05e-3、7.47e-4、6.55e-4、4.98e-4、2.84e-4J，保持阻尼2.64e-4J，移除能9.16e-5J；`dragDissipation`为1.24e-5与1.01e-5J（登记）|RY6（保持阻尼不记）、RY7（移除时不记开关能量）|
|W72段起点顺序含`setHandRotation`与`setBoundaryDrag`|W66的round气体球（1.3倍n_std恢复、开口、0.05m/s）与其右侧0.5h处back层的圆盘，两者带空气阻力，World默认阻力，默认摩擦，零重力；同一帧内六个命令：圆盘回normal、round得toMax、两个旋转设置都关闭、抓round顶点、移动圆盘、round改`φ_f=0.5`|三种命令次序12段逐位相同（状态哈希、对的转换、摩擦帧数、`ledgerInput`、`ledgerDissipation`、`dragDissipation`、`handWork`）；第一段对被加入，两只球各有朝向保持读数，自动打结，round的`D_ω`速率为0.3/s，圆盘的`φ_f`不变，round的drag行等于`φ_f=0.5`的独立值（1e-9）且与不改`φ_f`时不同；非法值使`setBoundaryDrag`抛出且状态不变|任一条不成立|转换excluded→deferred→admitted，保持2个，`D_ω`速率0.3/s，drag行2.369e-3J（`φ_f=1`时3.930e-3J），对独立值9.2e-16；非法值抛出|RY8（`setHandRotation`不刷新已按下的输入）、RY9（`setBoundaryDrag`不下传）|
|W73朝向保持随气体变质量重定基（合并后补做）|mole path上的round（零重力，World默认阻力），4rad/s自旋，toMax，第0段起被顶点抓取或移动锚点（目标静止）拿住，该输入的旋转设置关闭，每段一子步，72段；(d)为2rad/s，第1至12帧|(a)每段保持的`z`权重等于更新后的质量（逐位），`I_p`、`k_θ`、`c_θ`、`τ_max`、`τ_d`等于用更新后质量的`I(x0)`与相对新质心的力臂独立算出的值（相对1e-12），`k_θ`增长超过20%；(b)新保持的`θ(x0)`等于已提交保持的`θ(x0)`，目标仍为0（1e-12rad）；(c)第1段起每段`handWork`等于独立的开关能量`E_OH(x0;新)-E_OH(x0;旧)`（相对Σ\|开关\|为1e-12），Σ\|开关\|不少于最大`E_OH(x0)`的10%；(d)8、16、32子步一阶闭合，`gasInputWork`超过残差10倍|任一条不成立，或质量增长不足20%|grab：`k_θ` 0.770至3.746，最坏系数相对差7.4e-16，转角8.1e-15rad，`handWork`相对差0，开关能量合计1.03e-4J（最大`E_OH(x0)` 1.35e-4J）；move：`k_θ` 0.258至1.252，6.2e-16，7.2e-15rad，0，4.33e-4J（6.53e-4J）；(d) grab残差-7.36e-4、-4.93e-4、-2.92e-4J，比值1.69，move -5.81e-4、-4.16e-4、-2.54e-4J，比值1.63|RY11（不重定基）、RY12（重定基不记开关能量）|

W69(b)的力矩平衡不能直接用角动量变化对阻力力矩：`G_c`里材料的松弛行线性化在`x0`，对有限转角不严格转动不变，本夹具中它在`x1`处对质心有力矩（不开toMax时约为阻力力矩的7%，toMax时为其数倍），所以把World自己的无阻力装配放进平衡式，只把阻力换成独立值。`G_c`取自被测的World，这条判据核对的是「求解器的阻力项等于独立的阻力项」，不独立核对材料等保守项。

门的夹具与判据是这样定下的：W68先用0.5s窗口试跑，0.3m/s滚动在头0.5s里有瞬态（270下末速略高于初速），改为1s后三种起步的低速项份额都落在估计的0.85至1.24倍。W69(c)在4rad/s自旋时，8子步的残差还不单调（`φ_f=0`时同样如此，是toMax下自旋夹具的预渐近行为，与BFD无关），所以闭合改用2rad/s与1m/s。W71的`dragDissipation`约1e-5J，与刚硬手弹簧决定的残差同量级：把`C`加到1或把拖速加到1m/s，残差随之按比例增大，这个夹具做不到10倍。所以W71只登记drag，drag行本身由W69、W70逐段核对。朝向保持的移除能受`ζ=0.9`的强阻尼限制（自旋的能量大部分进了阻尼），只要求5倍。

## 红控登记

`math/red-registry.tsv`每行一个红控，共271个。列为新编号、原轨、原编号、故障、预定变红的门、故障描述来源、diff重生方式。

- R1至R110、RF1至RF4、RF6、RA7至RA21、RC1至RC25、RD1至RD40、RX1至RX17：编号、故障、预定门与来源照抄ACD的登记表。版本取ACD重生到其集成源码的diff。
- R23、R59、R73、R94、R110另有BFD分支的重生版本，两版并列处理。ACD版本在合并后的源码上下文不符，打不上：R23、R59、R73、R110的改动行与BFD版本相同，R94的改动行少了BFD给`HandInputs`加的`rotation:`参数，故障相同。所以取BFD版本，预定门取ACD与BFD两者的并集（BFD的W26、W43、W43、G7、G3都已在ACD的门里）。
- RB1至RB49：BFD的R111至R159按`RBk=R(110+k)`改名，与RC、RD同一做法。故障取BFD README的红控表，预定门取BFD的`run-math.sh`，都是BM门。
- RY1至RY10：本批组合门的红控，见上表与`tools/manual/RY*.py`。RY10是审查修复（I1）时新增的，即RY3去掉`formDragEvaluation`一处。
- 合并后补做：RY11、RY12（W73），RX7的预定门改为W62，共273个；重生后R101、RB27由上下文匹配改为按改动行重锚，改动行不变。见「合并后补做（2026-09-25）」。

重生（`math/regen.sh`）：`tools/make-table.py`列出每个红控的版本，`tools/regen.py`（从ACD复制，未改）把每个版本以`patch -F0`打到合并后的源码上，重新`diff -u`，并核对增删行与来源版本逐行相同；打不上的，按删除行在合并文件中唯一定位每个改动组，改动行仍取来源版本。结果（`math/regen-status.log`）：

- 上下文匹配245个。
- 按改动行重锚15个：R22、R55、R102、RD33（上下文因合并变化）、R94（合并后`HandInputs`的下一行多了ACD的`pairFilter`）、RX4、RX5、RX8至RX14、RX17（上下文是本批改写的统一账本注释）。改动行都与来源相同。
- 手工重生1个：RB6（BFD R116，计入孔环）。BFD的diff由Python的difflib生成，`diff -u`对这段插入的对齐与之不同，逐行核对判为「改动行不同」，所以由`tools/manual/RB6.py`按BFD `make-reds.py`的同一替换写出。
- 新增10个：RY1至RY10。

`math/run-math.sh`从ACD复制并扩展：WorldTests为128门，`SKIP_RED=1`只跑绿门，`NAMED_ONLY=1`让每个红控只跑其预定门（`WORLD_TESTS_ONLY`），绿门之后自动跑`compare-green.py`。红控判据不看退出码：日志里至少有一个FAIL，且每个预定门都有「FAIL <门> 」行，否则记CHECK FAILED。每个红控的日志`math/red-<编号>.log`在该红控结束时写盘。

单独验证（`SKIP_GREEN=1 NAMED_ONLY=1`，逐个编译，只跑预定门；结果在`math/selfcheck-named-gates.log`）覆盖RY1至RY9、RB6、15个重锚的红控，以及R23、R59、R73、R110（换用BFD版本），共29个，全部ok。审查修复后改了W68的注释与W69的判据，另在新源码上重跑了预定门为W68、W69的RY1至RY4与新增的RY10，5个全部ok（同一日志末段）。各RY的变红方式如下：

|红控|故障|变红的判据|
|---|---|---|
|RY1|`D_ω`系数乘10|W68 roll0.3的附加减速率0.40/s，末速只剩`φ_f=0`的67%|
|RY2|`D_ω`不进求解|W68低速项份额0.003/s，低于估计的一半|
|RY3|`D_ω`用World构造时的质量（求解与账本两侧）|W69(a) drag行与独立值相差44%|
|RY4|`D_ω`力臂相对原点|W69(a)相差190%|
|RY5|账本BFD与`D_ω`只记第一只球|W70(b)相差9.1%|
|RY6|保持阻尼不记|W71 grab的残差由-1.48e-5J变为-3.69e-4J，保持阻尼与移除能不再超过它的10倍与5倍|
|RY7|移除时不记开关能量|W71 grab的残差变为-1.48e-4J，同上|
|RY8|`setHandRotation`不刷新|W72第0段反序与正序不逐位相同|
|RY9|`setBoundaryDrag`不下传|W72 round的`φ_f`仍为1|
|RY10|只有求解侧的`D_ω`用World构造时的质量|W69(b)力矩平衡残差0.47（绿门9.9e-6），(a)与线动量仍通过|
|RY11|朝向保持不随气体变质量重定基（合并后补做）|W73 grab (a)：72段权重都是旧质量，系数最坏相对差0.79，`k_θ`停在0.770|
|RY12|随气体变质量的重定基不记开关能量（合并后补做）|W73 grab (c)：`handWork`对独立开关能量最坏差为Σ\|开关\|的5.4%|

另用已编好的RX4、RX5、RX17与R23二进制跑W68至W72，不作登记要求：RX4、RX5使W71变红，RX17使W69、W70、W71变红，R23（账本漏记270）使W72变红。

R1至R110、RF、RA、RC、RD、RX与RB中上下文匹配的245个只核对了diff能打上且改动行与来源相同，没有在合并源码上重新确认变红，以全量运行为准。

## 绿门

`math/run-math.sh`（`SKIP_RED=1`）。日志是审查修复后重跑的：`Kernel.swift`、`World.swift`等与`4c5cd82`逐字节相同，`WorldTests.swift`只改了W68的注释与W69的判据，与修复前相比只有W69的输出行变化（非确定性哈希的两份另有W2旧实现对照行，本来就不稳定）：

- KernelTests两后端59/59，日志与ACD、BFD逐字相同。
- WorldTests四份128/128：Accelerate单线程与portable，各带与不带`SWIFT_DETERMINISTIC_HASHING=1`。比对结果见「可比性」。
- P3-M接触单元门12/12，日志与两分支逐字相同。
- 一次绿门约7分钟（编译约1.5分钟，每份WorldTests约1分45秒）。

## 动态

`dynamics/spot-check.sh`在合并后的工作区源码上编译两个runner并各跑一条运行，再用ACD的`compare-results.py`逐行逐键比较（浮点按JSON文本逐位，只跳过提交号、任务号、开始时间与CPU计时字段），结果在`dynamics/spot-check.log`。两个runner如下：

- BFD的`HandDynamicsMain.swift`原样使用。
- ACD的`IntegrationDynamicsMain.swift`复制后只加一个`--form-share`选项，用来设`WorldConfiguration.boundaryDrag`。ACD的runner早于BFD，不加这个选项时，在合并源码上会以World默认`φ_f=1`运行。

|运行|比较|结果|
|---|---|---|
|BFD BD12停手静定`spin-move-round-1.0__def`（round以1m/s移动0.5m后停手保持10s，World默认阻力）|对BFD的`results-spin-move-round-1.0__def.ndjson.gz`|631行45389个值，0不同|
|ACD GD7 `ball`（默认摩擦），`φ_f=0`|对ACD的`results-ball.ndjson`|1579行154660个值，0不同|

所以BD12在合并源码上的读数与BFD相同：停手时`ω`=-0.785rad/s，4.28s静定，转角-68.0°，衰减率0.633/s（见BFD README的BD12表）。BD12没有地面也没有摩擦，合并进来的摩擦、层级与气体在这条运行里都不起作用。ball的`φ_f=0`运行说明ACD的动态在关掉BFD时不变。

BFD开时（World默认）的GD7 ball（`dynamics/spot-summary.json`，与同一runner的`φ_f=0`对照）：

|量|`φ_f=0`|World默认|
|---|---|---|
|完成、拆分、交叉、反三角|1578段完成，0、0、0|1578段完成，0、0、0|
|接触段（s）|4.804至4.904|4.875至4.975|
|最小球间隙、地面间隙|7.49e-6m、8.75e-6m|7.62e-6m、8.78e-6m|
|全程A的位移（mm）|(-0.91, -0.06)|(-2.06, -0.18)|
|有手输入期间B的转角（°）|-17.2至35.2|-16.6至27.9|
|末态B相对A的水平距离（mm）|417.2|400.8|
|累计残差（J）|-7.99e-4|-7.92e-4|
|`dragDissipation`、`frictionDissipation`（J）|2.22e-3、8.61e-6|3.04e-3、7.93e-6|
|`handWork`、`handDissipation`、`materialDissipation`（J）|4.63e-3、1.07e-3、3.33e-4|4.96e-3、1.11e-3、3.21e-4|

BFD整体（三次项、低速线性项与`D_ω`）开启后，B仍从A上表面拖过（接触0.1s），接触晚0.07s，A被多推1.2mm，B的最大正转角由35°降到28°（与BFD README的GD7「B的最大转角24.7°对270的30.4°」同向；那一条没有摩擦，口径不同），drag增加37%。残差与`φ_f=0`相差不到1%。三条运行连编译约1分18秒。

这两个差别各来自哪一项，由`dynamics/spot-attribution.sh`补跑的两条中间设置给出（审查I2；同一runner加`--viscous-speed`与`--rotational-damping`两个选项，`dynamics/spot-attribution.json`，两条连编译约42秒）：

|量|`φ_f=0`|只有三次项（`v_n=v_t=0`，`k_ω=0`）|三次项加线性项（`k_ω=0`）|World默认|
|---|---|---|---|---|
|B的最大正转角（°）|35.2|31.0|30.8|27.9|
|`dragDissipation`（J）|2.22e-3|2.82e-3|2.87e-3|3.04e-3|
|接触开始（s）|4.804|4.842|4.838|4.875|
|全程A的x位移（mm）|-0.91|0.45|0.45|-2.06|
|累计残差（J）|-7.99e-4|-7.95e-4|-7.95e-4|-7.92e-4|

按这条链逐项加入：转角的7.3°里，外环三次项约4.1°，线性项约0.2°，`D_ω`约3.0°；drag增加的8.3e-4J里，三次项约6.0e-4J（73%），线性项约0.5e-4J，`D_ω`约1.8e-4J。每加一项轨迹都随之改变（接触时刻与A的位移不单调），所以这是沿这一个加入次序的差分，不是可加的分解，换一个次序数字会不同。四条运行都是0拆分、0交叉、0反三角。

## 与1.x的差异

本批没有跑1.x对照，只列合并后原型与1.x在这些语义上的已知差异。

- 空气阻力：1.x的`SoftBalloon.applyDragImplicit`对每条边（含孔环）的两端点加单侧法向阻力，产品路径用`dragAngularClamp`事后扣回整流出的角动量（决策112）。2.x是外环上的冻结几何凸耗散势（BFD），孔环不计，另有低速线性项与只作用于刚体转动的`D_ω`（设计第1节与增补A）。
- 滚动阻力：`D_ω`在地面无滑滚动时给出约0.1/s的附加减速率（W68）。1.x没有对应项，这个减速与1.x是否一致没有核对。
- 旋转设置项：两个设置项只在2.x原型里实现，1.x legacy引擎不随本设计获得（设计增补A.2.9），1.x设置界面没有改。
- 沿用ACD的1.x语义不变，例如移除中的球保留窗与窗摩擦（1.x `isRemoving`）。

## 未决

- 已解决：朝向保持的质量与系数原先不随气体变质量更新，编排者裁决19定为段起点变质量更新之后按新质量重定基，已在合并后补做实现（W73）。
- `setBoundaryDrag`是本批为命令次序门补的World接口，BFD设计只写了构造时下传。它按离散命令、不记开关能量处理，产品接入时是否以这个接口响应设置变化，待产品接入设计确认。
- World默认保持BFD分支的`formDragShare=1`，ACD的动态结论（GD2、GD7、combo）是在`φ_f=0`下得出的。本批复跑了ball，合并后补做复跑了wall与combo（见该节）；P3-B的GD4等其余动态在BFD开时仍没有复跑。
- 全量红控（271个乘128门）没有跑，见下。

## 限制

- 组合门都是数学门或短动态门，夹具为round、圆盘与方形之外没有别的形状；W68只测了round在平地上，放气态与其它形状的滚动阻力没有测。
- W69(c)与W71中drag行不足残差10倍（前者是0.16J气体输入的数值误差，后者是手弹簧的数值误差）。drag行的正确性由W69(a)、W70(b)逐段对独立值核对，闭合门只保证这几行没有破坏一阶收敛。
- W69(a)、W70(b)与W72的drag行判据都是在求解器自己给出的`x1`上重算账本，只核对账本一侧。求解侧的阻力项只有W69(b)的力矩平衡在充气单球上核对（`RY10`）。多球岛里某只球的`D_ω`不进求解这类故障，W70、W72不能分辨（审查的旁证：只改装配、岛内第二只球`k_ω=0`时两门仍绿；这两个夹具里B不自旋，故障量本来就小），本批没有为此补门。
- W69(b)的力矩平衡用被测World自己的无阻力装配`G_c`，只核对求解器的阻力项，不独立核对材料等保守项。
- W71的移除能只要求5倍残差；RY7使W71变红，说明这一行的缺失能被分辨。
- 动态只抽查了两条，且都是逐值比对加一条BFD开时的读数（另有两条只为归因的中间设置）；合并后补做加了wall与combo，P3-B的GD4等在BFD开时没有复跑。CPU计时与其它进程并发，只作量级。
- 245个上下文匹配的红控没有在合并源码上重新确认变红；R1至R91的预定门沿用ACD「P3-B与P3-A全量日志变红门的交集」，合并后是否仍全部变红以全量运行为准。

## 全量红控

由编排者运行（任务标识P3-INTEG-BFD-RED）。合并后补做之后受影响的36个红控另见「合并后补做（2026-09-25）」。每个红控编译约1.5分钟、全部128门约2分钟（4路并行时每个红控约4分钟），271个红控4路并行约4.5小时，加绿门约7分钟，估计4至5小时，超过1小时，交需求方在本机运行。须在审查修复提交或之后运行（之前的提交没有RY10与W69(b)的力矩平衡），命令在运行时取当前HEAD写进日志首行：

`cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-integ-bfd-2026-09-24 && M=data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math && (echo "P3-INTEG-BFD-RED commit $(git rev-parse --short HEAD) start $(date '+%F %T')"; bash $M/run-math.sh; echo "P3-INTEG-BFD-RED end $(date '+%F %T')") 2>&1 | tee $M/run-math-full-$(date +%Y%m%d-%H%M).log`

每个红控结束时写盘`math/red-<编号>.log`，状态行逐个输出。中断后可用`SKIP_GREEN=1 RED_LIST="..."`补跑余下的红控。

## 审查与修复

合并提交之后的独立审查与对抗核验确认了3条，逐条处理如下。验证都是定向的：改后的W68、W69单门在两后端运行，预定门为W68、W69的红控单独编译只跑预定门，全部绿门重跑一遍，全量红控仍由编排者运行。

|编号|级别|问题|修复|验证|
|---|---|---|---|---|
|I1|major|W69只核对账本drag行。求解侧的`D_ω`若用旧质量，(a)在求解器自己的`x1`上用更新后质量重算，与账本仍一致；(b)的线动量对任何一致的质量都不含`D_ω`净力；闭合几乎不变。所以README称W69(a)证明「`D_ω`按更新后质量归一」超出证据，`RY3`同时改了求解与账本两处|W69(b)加Newton目标的力矩平衡：在收敛的`x1`处，`Σ(x1-c)×(G_c+∇D)`相对`Σ\|x1-c\|\|∇D\|`不超过1e-3，`G_c`为World自己的无阻力装配（含朝更新后质量的惯性目标），`∇D`为用更新后质量独立求出的阻力梯度（`independentDragRow`加返回逐粒子梯度）。审查建议的「角动量变化等于阻力力矩」不成立：材料松弛行线性化在`x0`，本夹具中在`x1`处对质心有力矩（不开toMax时约为阻力力矩的7%，toMax时为其数倍），所以平衡式里保留`G_c`。新增红控`RY10`（RY3去掉`formDragEvaluation`一处，只有求解侧用World构造时的质量）。README摘要、段起点顺序的理由、W69表行与限制改为：(a)只核对账本，(b)核对求解|绿门残差9.9e-6（Accelerate与portable相同）。`RY10`在修复前的W69上通过（worstRowRel 7.57e-16、动量2.17e-11、`D_ω`净力4.64e-15、残差(32) -2.342e-4J，与审查的复现一致），修复后W69(b)残差0.47而变红，(a)仍过；RY3、RY4仍由(a)变红，RY1、RY2仍使W68变红（`math/selfcheck-named-gates.log`末段）。WorldTests四份128/128，确定性哈希下ACD的101门与BFD的82门仍逐行相同，W68至W72中只有W69的输出行变化（多一项`worstTorqueResidualRel`），其余读数不变；原有270个红控的diff重生后逐字节不变|
|I2|minor|动态一节把B最大转角的下降与drag增加37%归因于`D_ω`，但只跑了`φ_f=0`与World默认两条|「动态」改为BFD整体开启后的读数，不指明成分；补跑`dynamics/spot-attribution.sh`的两条中间设置（只有三次项；三次项加线性项、`k_ω=0`），按加入次序给出逐项差分并注明不是可加分解。`analyze-spot.py`加可选的输出名与运行列表，默认输出不变|两条运行完成，0拆分、0交叉、0反三角；按默认参数重跑`analyze-spot.py`，`spot-summary.json`逐字节不变。转角下降里三次项约4.1°、`D_ω`约3.0°，drag增加里三次项约73%，原文把两者都记在`D_ω`名下不对|
|I3|minor|W68的函数头注释写0.5s（60帧）与「保留一半速度」，代码是1s（120帧）与默认末速不低于`φ_f=0`的80%|注释改为1s（120帧、每帧2子步）、0.5s窗口的瞬态原因，以及代码中的两条判据（滚动起步三种设置的`\|ω\|R/v`在0.8至1.2之间，滑行起步默认不低于`φ_f=0`的0.8倍；默认末速不低于`φ_f=0`的80%），线性项的余量写明0.05/s|只改注释，W68读数与修复前逐位相同|

未修的：审查对W70(b)、W72的旁证（岛内第二只球的`D_ω`不进求解时两门仍绿）没有补门，理由是这两个夹具里B不自旋，要分辨需要另设夹具，而单球求解侧已由W69(b)核对；已写进「限制」。

## 合并后补做（2026-09-25）

分支`claude/v2-integ-bfd-fix-2026-09-25`，基点`9e3bfd4`（本README上面各节所在的集成头），任务标识`P3-INTEG-BFD-FIX`。编排者同时在另一个worktree对`9e3bfd4`跑全量红控（P3-INTEG-BFD-RED），本分支没有碰它。补做四项：RX16的测试缺口、RX7的登记、朝向保持随气体变质量重定基、wall与combo在BFD开时复跑。验证限于下列绿门、单独验证的红控与四条动态，全量红控没有跑。

### RX16与W67(e)的逐段核对

集成ACD的全量红控（P3-INTEG-ACD-RED）发现：故障RX16（有对的转换的段不记`frictionDissipation`）在W67(e)下不变红。漏记的只是两个转换段，漏记量随子步一阶缩小，r(16)/r(32)为1.97仍在1.5至2.5之间，`frictionDissipation`也仍超过残差10倍，所以闭合判据放过了它。

补法：W67(e)的夹具（两扇重合、分属normal与back层的上升直角窗以0.1m/s带着方块滑动，第2帧改back、第3帧改回）在32子步下逐段推进，每次`step`只走一段（`carriedFrictionPieces`）。每段之前在副本上取本段的`W0`（本段的窗分段）与`advancePairStates`的转换，再用`frictionFrames`取冻结在`x0`的帧，即World在该段冻结的帧，帧数须与段诊断的`frictionFrames`相同。每段之后，每个帧的滑移`s=t·Σ_k c_k(x1_k-x0_k)`取已提交的球位置与`W1`处的窗节点，独立耗散为`μλ f1(|s|; v_ε h)|s|`，`f1`直接取`P3ContactMath`的`SmoothCoulomb.f1`，不经`FrictionRow.dissipation`与`World.frictionDissipation`。口径：账本的`frictionDissipation`与本段独立值之差相对本段独立值不超过1e-9；独立值为0的段，账本必须恰为0。另要求两个转换段都有帧，且各自的独立值不少于全部有帧段平均值的1e-3，保证漏记能被看出。

读数（`math/green.log`）：有帧的段384个，转换段2个，其中较小的独立值1.34e-6J，全部有帧段平均4.86e-7J；逐段最坏相对差为0（逐位相同）；384段独立值合计1.8658861744150733e-4J，与(e) 32子步闭合的`frictionDissipation`逐位相同，说明逐段推进与每帧32子步推进是同一条轨迹。闭合部分的读数不变。

RX16（只跑W67，以及全量129门各一次）：W67(e)在逐段核对处失败，最坏相对差1.0（两个转换段记了0）。与W67有关的其余红控在新W67下都仍变红：RX8、RX17在(a)，RX9在toMax，RX10在toStandard，RX11至RX14在(d)（`math/selfcheck-named-gates.log`末段）。

### RX7的登记

集成ACD的全量红控中，RX7（摩擦帧在段起点层级转换之前构造）先使W62失败（(b)移除中的球建了地面帧），随后进程崩溃，登记的W66没有运行。本分支在合并源码上以全量模式重跑：W62失败，95个门通过之后，下一个门W63在World的前置条件处陷入trap（-O构建没有消息，退出码133）。用同一个二进制单跑：W63与W67都崩溃，W66能运行并失败（(i)转换段的帧数0对2）。全量运行里门序固定，W66在W63之后，不改门序就不能让W66在崩溃前运行，所以登记表的预定门改为W62（`tools/registry.py`的`gate_override`，登记表最后一列写明缘由）。按新登记，RX7在全量运行中变红。

### 朝向保持随气体变质量重定基

编排者裁决19：边界阻力合入后发现，朝向保持的`z`权重、`I_p`与系数`k_θ`、`c_θ`、`τ_max`、`τ_d`只在按下或重定基时取当时的质量，充气后不更新，保持相对变弱。改为在段起点的气体变质量更新之后按新质量重定基。

实现（`World.swift`）：`HandInputs.prepareOrientation`多一个参数`inverseMasses`，由`World.prepareHandPiece`传入第1步更新后的质量。每只有保持的球，若保持粒子的质量`1/m⁻¹`与保持里存的质量不逐位相等，就调用`OrientationHold.rebased(at:anchors:masses:)`：`θ(x0)`按旧权重算，新参考取`R_{-θ(x0)}(x0-c(x0))`，质心`c`、`I_p`与`z`的权重都用新质量，于是新保持在`x0`处的`θ`与旧保持相同，`δ`与目标角连续，不在段内跳变；各锁定输入的系数按新`I_p`与相对新质心的力臂重算，与`κ(x0)<0.98`的重定基一样。它记为一次开关（`orientationSwitched`），由`orientationRecord`按`admissionEnergy`的口径把`E_OH(x0;新)-E_OH(x0;旧)`记进`handWork`。之后才检查`κ(x0)`。`D_ω`本来就在Kernel里用更新后的质量，这里两者一致。质量不变的球（没有气体，或气体不变质量的段）不重定基，结果逐位不变：确定性哈希下与`9e3bfd4`的128个门相比，只有W72的读数变化（它的round是气体球，被抓取锁定且toMax），其余127门逐行相同，BM17至BM21也不变。手弹簧自己的系数（按下时的质量）不在本裁决范围内，没有改。

W72的读数：第一段drag行2.3686377e-3J变为2.3687630e-3J，`φ_f=1`时3.9301325e-3J变为3.9302809e-3J，对独立值的相对差9.2e-16变为1.1e-15，三种命令次序仍逐位相同。

新门W73（见「组合门」表）：一只round在mole path上（零重力，World默认阻力）以4rad/s自旋并toMax，第0段起被顶点抓取或移动锚点拿住（目标静止），该输入的旋转设置关闭，每段一子步72段。第0段把质量从第二阶段标准质量带到`M(n0)`，其后每段都有变质量，惯性质量0.0306至0.0859kg。每段核对：(a)保持权重逐位等于更新后的质量，`I_p`与四个系数等于独立值（最坏相对差7.4e-16与6.2e-16），`k_θ`由0.770增至3.746（grab）、0.258增至1.252（move）；(b)`θ(x0)`跳变最多8.1e-15rad，目标一直为0；(c)第1段起（没有手事件、目标静止、目标角速率为0）每段`handWork`与独立开关能量逐位相同，开关能量合计1.03e-4J与4.33e-4J，是各自最大`E_OH(x0)`（1.35e-4J、6.53e-4J）的76%与66%；(d)2rad/s的闭合一阶收敛（比值1.69、1.63），`gasInputWork`约0.16J超过残差10倍，`massAccretionLoss`、`handWork`、`handDissipation`只登记：残差是0.16J气体输入的数值误差，与W69(c)相同，开关能量的记账由(c)逐段核对。

红控：RY11（不按新质量重定基）使W73 grab在(a)失败（72段都是旧权重，系数最坏差0.79，`k_θ`停在0.770）；RY12（重定基不记开关）使W73 grab在(c)失败（最坏差为Σ\|开关\|的5.4%）。

### wall与combo在BFD开时复跑

`dynamics/wall-combo.sh`在`debda09`的源码上编译ACD的`IntegrationDynamicsMain.swift`（加`spot-check.sh`的`--form-share`），默认摩擦（气球滑块80即μ=1.0，窗滑块60即μ=0.375），各跑`φ_f=0`与World默认一条，结果在`dynamics/wall-combo/`。两条`φ_f=0`与ACD的结果逐值相同：wall 537行45080个值、combo 433行41008个值，0不同（`wall-combo.log`）。GD2判据由P3-B的`analyze-hand-dynamics.py`给出（`hand-dynamics-summary.json`），账本与combo读数由ACD的`analyze-integration.py`给出（`integration-summary.json`）。四条连编译约1分钟。

贴墙保持wall-round-normal（GD4、GD2）：

|量|`φ_f=0`|World默认|
|---|---|---|
|完成、拆分、交叉、反三角|536段完成，0、0、0|536段完成，0、0、0|
|保持段顶点20Hz以上占比最大/中位|2.40e-4 / 4.96e-5|1.85e-4 / 3.80e-5|
|相邻子步反转最多/中位（次/s）|3.98 / 1.33|3.98 / 1.33|
|手力20Hz以上占比|1.13e-4|8.56e-5|
|GD2三项（占比、手力、反转）|过、过、不过|过、过、不过|
|保持段弹簧力（N）|1.113至1.116|1.113至1.116|
|最小窗间隙（m）|6.10e-6|6.11e-6|
|松手后质心vx（m/s）|-0.0610|-0.0415|
|松手后1s的窗间隙（mm）|76.6|72.1|
|累计残差（J）|-2.402e-3|-2.405e-3|
|`dragDissipation`、`frictionDissipation`（J）|5.25e-3、3.16e-5|4.33e-3、3.09e-5|

GD2在贴墙保持下的结论与`φ_f=0`相同：占比与手力都远低于5%，最大反转仍为3.98次/s，按反转判据不成立，中位1.33次/s不变；BFD开时顶点占比与手力占比还略低。区别在松手后：BFD（外环三次项加线性项）对松手后离墙的运动阻力更大，质心速度-0.042对-0.061m/s，1s后离墙72对77mm。

组合场景combo：

|量|`φ_f=0`|World默认|
|---|---|---|
|完成、拆分、交叉、反三角|432段完成，0、0、0|432段完成，0、0、0|
|最小球间隙、地面间隙（m）|7.29e-6、8.43e-6|7.59e-6、5.77e-6|
|接触段（s）|0.625至0.713、0.817至0.950|0.571至0.658、0.721至0.962|
|首次接触法向|(-0.85, 0.53)|(-0.77, 0.64)|
|松手时球间距|0.89mm|8.5e-6m（仍在接触中）|
|保持段弹簧力（N）|0.034至0.053|0.036至0.046|
|B的位移、转角|+40.7mm；-19.6°至13.8°|+57.0mm；-16.8°至11.7°|
|A的位移（mm）|(-1.3, -0.8)|(-12.5, -0.8)|
|松手后1s的球间距（mm）|42.0|34.2|
|累计残差（J）|-9.14e-4|-8.97e-4|
|`frictionDissipation`、`dragDissipation`（J）|2.15e-4、9.16e-5|3.08e-4、2.19e-4|
|`handWork`、`handDissipation`（J）|2.316e-3、1.041e-3|2.458e-3、1.092e-3|

BFD开时combo照常完成，0交叉、0拆分、0反三角，最小地面间隙5.8e-6m仍在屏障内。接触提前约0.05s，第二次接触持续到松手之后（0.721至0.962s），A被推动12.5mm（`φ_f=0`时1.3mm），摩擦耗散多43%，B的转角范围略小。combo没有GD2判据（ACD只对wall与ball算GD2），这里只登记读数。残差与`φ_f=0`相差2%，两者轨迹不同，这一比对不作账本结论，账本闭合以W67、W69、W73的子步收敛为准。

### 绿门与单独验证

绿门在`debda09`上运行（`run-math.sh`的绿门部分，拆成两条命令、每条内两份WorldTests并行，命令与日志文件相同）：KernelTests两后端59/59；WorldTests四份129/129；P3-M 12/12。`compare-green.py`加了第三个参照，即本集成在`9e3bfd4`的日志，并在比对前去掉W67新增的逐段读数`perPiece32: ...`：确定性哈希下ACD的101门与BFD的82门仍逐行相同（portable同样，W62、W64、W67对`479169a`的portable日志），对`9e3bfd4`的128门只有W72不同，W73为新门（`math/compare-green.log`）。Accelerate与portable的W73读数相差约1e-10（相对），判据两边都通过。

红控重生（`math/regen.sh`）后273个diff的增删行与重生前逐行相同，只有行号变化；R101（手目标在段起点取值）与RB27（重定基时重置`δ`）的上下文因`preparePiece`与`rebased`的签名改动而变，改为按改动行重锚。

单独验证（`math/selfcheck-named-gates.log`末段，Accelerate单线程）：只跑预定门的有RX8至RX14、RX16、RX17、RY6至RY9、RY11、RY12、R101、RB27，共17个，全部变红；全量模式（129门）跑了RX7与RX16，按新登记变红。

### 编排者重跑受影响的红控

`9e3bfd4`的全量红控结果对其余红控仍适用：它们的diff增删行不变，所涉代码与本分支改动无关，新增的W73与W67(e)只在各自的门内。需要在本分支（或其合并结果）上以全量模式重跑的是：预定门为W62的RX7、W67的RX8至RX14、RX16、RX17、W72的RY8、RY9与W73的RY11、RY12，按改动行重锚的R101、RB27，以及故障或diff上下文落在手输入与朝向保持代码上的红控（R110、RB19至RB26、RB28至RB30、RB36、RB37、RB43至RB46、RY6、RY7；重定基逻辑有改动）。共36个，每个约3.5分钟，4路并行约35至40分钟：

`RX7 RX8 RX9 RX10 RX11 RX12 RX13 RX14 RX16 RX17 R101 R110 RB19 RB20 RB21 RB22 RB23 RB24 RB25 RB26 RB27 RB28 RB29 RB30 RB36 RB37 RB43 RB44 RB45 RB46 RY6 RY7 RY8 RY9 RY11 RY12`

命令（任务标识P3-INTEG-BFD-FIX-RED，在合并了本分支的worktree里运行，日志首行写HEAD）。须等P3-INTEG-BFD-RED结束后再运行：两次运行同时占4路会互相拖慢，且旧版`run-math.sh`的构建目录固定为`$TMPDIR/balloon-v2-integ-bfd/math`，两次运行会互相删改同名红控的源码与二进制。本命令另用`MATH_SCRATCH`指定`balloon-v2-integ-bfd-fix/math`，与全量运行的目录分开；P3-INTEG-BFD-RED结束前也不要把本分支合入`v2-integ-bfd-2026-09-24`的worktree，那里每个红控开始时才读取源码与diff，中途换文件会让后面的红控跑在新源码上。

`cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-integ-bfd-fix-2026-09-25 && M=data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math && (echo "P3-INTEG-BFD-FIX-RED commit $(git rev-parse --short HEAD) start $(date '+%F %T')"; MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-bfd-fix/math" SKIP_GREEN=1 JOBS=4 RED_LIST="RX7 RX8 RX9 RX10 RX11 RX12 RX13 RX14 RX16 RX17 R101 R110 RB19 RB20 RB21 RB22 RB23 RB24 RB25 RB26 RB27 RB28 RB29 RB30 RB36 RB37 RB43 RB44 RB45 RB46 RY6 RY7 RY8 RY9 RY11 RY12" bash $M/run-math.sh; echo "P3-INTEG-BFD-FIX-RED end $(date '+%F %T')") 2>&1 | tee $M/run-math-fix-red-$(date +%Y%m%d-%H%M).log`

若要全部273个在合并结果上重跑，用「全量红控」一节的命令（在本分支上约4.5至5小时）。

### 限制

- W73只测了round与零重力、静止目标的抓取与移动；充气中移动目标、同时有两个锁定输入、放气（质量减小）时的重定基没有单独的门。放气时同一代码路径生效（质量不同就重定基），没有夹具核对。
- 重定基每个有变质量的段都执行一次，每次是O(n)的参考重算，没有计时。
- W73(d)与W69(c)一样，残差由气体输入的数值误差决定，开关能量（约1e-4J）小于残差，闭合只保证没有破坏一阶收敛，记账由(c)逐段核对。
- 动态复跑只有wall与combo各一条，BFD开时的差别是整体开关的读数，没有按成分归因。

### 审查F1：重跑命令与全量运行共用构建目录

独立审查指出，`run-math.sh`的构建目录固定为`$TMPDIR/balloon-v2-integ-bfd/math`，`red()`对每个红控先`rm -rf`再打补丁、编译、运行。若在P3-INTEG-BFD-RED结束前从终端启动上面的P3-INTEG-BFD-FIX-RED命令，两次运行用同一目录，RX7至RX17、RB19至RB46、RY6至RY12会互相删改源码与二进制，结果可能是编译错误、跑错补丁或误报`CHECK FAILED (no FAIL)`，而原来的命令没有写须等全量运行结束。

此条成立，修改如下：

- `run-math.sh`的构建目录改为`${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-integ-bfd/math}`，默认值不变，所以全量运行的命令与目录不受影响；脚本头注释写明两次运行不得共用该目录。
- 上面的重跑命令加`MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-bfd-fix/math"`，并写明须等P3-INTEG-BFD-RED结束后再运行，结束前也不要把本分支合入全量运行所在的worktree。
- 进展记录（main上的handoff文件）里交出此命令的地方不在本分支，由编排者同步同一条说明与新命令。

本分支此前的单独验证没有与全量运行冲突：执行者的会话里`TMPDIR`指向会话自己的scratchpad，那些红控建在scratchpad下的`balloon-v2-integ-bfd/math`，全量运行的目录（`/var/folders/.../T/balloon-v2-integ-bfd/math`）里没有RX、RB19至RB46或RY的目录（审查在02:52的`ls`也是如此）。修改后的验证：`MATH_SCRATCH`指向scratchpad下的`f1-check/math`，`SKIP_GREEN=1 NAMED_ONLY=1 RED_LIST="RY11"`运行，RY11照常使W73变红，构建目录只出现在`f1-check/math`，全量运行的目录前后都是同样的条目、没有RY11（`math/selfcheck-named-gates.log`末段）。`regen.sh`的输出目录`$TMPDIR/balloon-v2-integ-bfd/regen`不在交出的命令里，全量运行也不用它，未改。

## 提交

|提交|内容|
|---|---|
|`4a4365d`|合并提交（冲突两侧并存）|
|`be46d39`|ACD测试段固定`.decision270`|
|`4c5cd82`|`setBoundaryDrag`、`storedBodyPotential`的`includeDrag:false`、账本注释与W68至W72|
|`6054311`|红控统一、重生工具、登记表、run-math与绿门日志|
|`ed7b3ed`|动态抽查|
|`d0424aa`|README|
|`9e3bfd4`|审查修复：W69(b)力矩平衡、W68注释、RY10与登记表、归因运行、README与绿门日志|
|`57bcad6`|合并后补做：朝向保持随变质量重定基、W67(e)逐段核对、W73、RY11与RY12、RX7登记、diff重生、run-math与compare-green|
|`debda09`|合并后补做：W73判据次序、绿门日志与单独验证|
|本节所在提交|合并后补做：wall与combo动态复跑与README|
