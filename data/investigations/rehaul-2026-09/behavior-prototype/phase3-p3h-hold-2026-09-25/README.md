# P3-H跟进：退避后刚体模态保持（Q77）、HD7硬门、Newton批红控登记修正（2026-09-25）

2026-09-26全量P3-HOLD-RED已完成：KernelTests两后端各59/59、WorldTests四档各148/148、P3-M接触12/12，316个红控全部按登记变红；原始日志和汇总见`math/FULL-RUN.md`。因此本批可合入main并登记决策288。Q78的F2死区候选在另一独立分支，未包含于本次全量。

Claude Opus 5.5，worktree分支`claude/v2-p3h-hold-2026-09-25`，基点main `841746b`（含P3-H决策287）。只改了`World.swift`、`WorldTests.swift`与统一红控登记（`phase3-integration-bfd-2026-09-24/math`的`regen.sh`、`tools/registry.py`、`tools/manual/RH23.py`至`RH29.py`、重生的diff与登记表）；`Kernel.swift`、`P3ContactMath.swift`、`P3RetreatController.swift`、`Sources`、`Tests`未改，KernelTests与P3-M接触门没有重跑。

提交：`5a9ec77`（实现与round参数扫描）、`0b747c9`（HD7、HD2的0拆分判据、登记修正与RH23至RH29）、`488d35a`（绿门与第一批单跑）、`c60ac01`（HD1窗口提前抬起、第二批单跑），本README与动态结果在其后的提交。动态全部在`c60ac01`上运行（`World.swift`自`0b747c9`起未变）。

## 独立审查F1至F5（2026-09-26）

提交：`fbda959`（F3的V*裁剪、HD7(a)(e)(f)、HD8）、`a196d6b`（动态复核、RH30至RH34、regen）、`6b6a629`（红控单跑与四份绿门）、本README在其后。五条都成立并已处理；F2的根本部分（viscous刚体模态阻尼在round上的恢复减慢）需需求方目检决定，本批只把它缩小了。

- F1（major，成立）：HD7只在disc上把关，round上k/T的依据没有门。新增HD8：动态runner的round hd1-50原样搬进WorldTests（`roundHoldRelease`，271面构造、1.x惯性质量、空气阻力、fill 0.5、产品默认摩擦、窗口0.3m/s压到0.35H），标准保持下退避后1.5s内轮廓顶点抬升≤15mm、质心末高不超过起始30mm。读数与runner逐位相同（最高点抬升2.39mm、末质心(−0.0152, 0.2344)、高度0.95用时0.608s），单跑约14s。红控RH30（T=0.3s）与RH31（k=2000/s、T=0.3s，审查的变异）在HD8变红（抬升73与334mm）。
- F2（major，成立，交需求方）：round上形状恢复明显变慢。F3的修正顺带改善了它：round hd1-50原来在退避时窗口仍在下降（V*y=−0.128m/s），旧的保持在整个窗口里把质心往地面压；裁掉后高度0.95用时round三档为0.600、0.608、0.642s（原0.92、0.83、0.64s，无保持0.05至0.11s，仍慢5.9至12倍），donut hd1-50为0.275s（原0.558s），最高点抬升都在4mm内。剩下的慢是本形式的内禀代价：质心速度阻尼分不清「贴地恢复所需的质心上升」和「弹飞」，缩短T或加大k就回到弹起（F1的两个红控）。这不能靠调参解决，合入前须需求方目检；若不接受，改形式（只阻尼接触片的离地速度、或沿接触法向放开目标并在末段制动），再用HD8重新把关，都不在本批。
- F3（minor，成立，已修）：退避时刻若球触地（有自由粒子离地<h，与地面接触的激活条件相同）且V*y<0，V*y取0（`WorldRetreatHoldTerm.touchesGround`，`retreatHoldTerms`）；只处理地面，其它窗口在退避后与球不同层，别的球不在本批。HD7(b)与(e)的目标比较改成裁剪后的V*。新增HD7(f)：滑块50、窗口以0.2m/s下降到0.05m（退避时仍在下降），V*=(−0.0010, −0.1005)，目标(−0.0010, 0)，高度0.95用时0.200s，与窗口停住时的(b)相同（门限1.25倍），最高点−4.41mm，末态静止。红控RH34（不裁剪）在HD7变红（先在(b)滑块50的目标比较处失败；审查的探针里同一情形高度0.95用时0.275s，(f)的1.25倍门限也会拦住）。
- F4（minor，成立，已补）：压扁退避的保持没有门。新增HD7(e)：滑块100（不按挤压退避）、面积亏空门限0.05、窗口压到0.12m直到6s，第375帧（3.125s，满crushDelay）压扁退避，保持在切换帧第一段开始、原因为crush，释放最高点−5.0mm、质心上升85.8/自然90.1mm；关保持对照被弹起92.9mm。红控RH32（reasons去掉.crush）在HD7(e)变红。
- F5（minor，成立，已补）：HD7(a)的disc质量均匀，查不出平移份额用1/N。(a)改为非均匀质量（每个粒子0.5至1.5倍，中心3倍），闭式、二次模型、形变模态（按质量加权的质心去掉平移与转角）照旧逐项成立。红控RH33（份额1/N）在HD7(a)变红（能量0.0013049对闭式0.0013431）。

HD7变了，RH23至RH29也重新单跑，全部仍在HD7变红（`math/named-only-review/`，12个）。四份绿门148/148（`math/green*.log`）；compare：旧146个门中只有HD1、HD4、HD6相对main变（与本批审查前相同），除HD7外其余门的输出与`0eb5e8a`的绿门日志逐行相同（F3在HD1里没有改变任何读数：那里窗口在退避时已停住），新增HD7、HD8。受影响红控之外的全量红控仍交编排者（文末命令已更新为316个）。

## 进度

1至5都已完成，独立审查F1至F5已处理（见上节）。未做：全量红控（交编排者，见文末命令）；F2的需求方目检。

## 做法

`WorldRetreatConfiguration.hold: WorldRetreatHold?`，默认`.standard`，随`retreat`一起开；设为nil即P3-H的行为（HD7的对照）。

- 开始：帧首的控制器步仍待提交（`retreat.pending`非nil，即本帧第一个段，拆分时是第一个子段）时，凡本帧最后一个事件是挤压、压扁或遮盖退避（`reasons`，压扁是挤压的同类，按储能释放一并加上）的球，在该段起点记下`WorldRetreatHoldState(start: 段起点时间, velocity, angularVelocity)`，刚体速度取已提交状态：V=Σm v/M，ω=Σm r×(v−V)/I（绕质心）；球触地且V的y分量指向地面时把它取0（审查F3）。这一段正是层级命令与物体对转换生效、窗口势垒被移走的那一段。状态写在trial上，随段提交，段失败不提交（与控制器状态同一原子性）。返回或其它事件不结束保持（释放照样在进行）；新的退避重新开始。
- 每段的项（`WorldRetreatHoldTerm`，段起点冻结，按当前自由粒子质量）：c0=Σm x0/M，r0=x0−c0，I0=Σm|r0|²，p(x)=Σ(m/M)(x−x0)，q(x)=Σ(m perp(r0)/I0)·(x−x0)（与D_ω同一线性化转角），
  `E_hold = w·k/(2h)·[M|p − V*h|² + I0(q − ω*h)²]`。
  它是二次的：三条稠密低秩行（x、y平移与转动），曲率`w k M/h`与`w k I0/h`，Hessian精确；只作用于刚体模态，p=q=0的形变位移既不改变E也不受力（HD7(a)）。目标是退避时刻的刚体速度，所以原本运动的球保持运动（HD7(d)），原本静止的留在原地。重力与接触照常，球底贴地从扁变圆时质心升高属预期。
- 它是耗散势（与D_ω同类）：进Newton目标（`addRetreatHoldTerms`在`assemble`里，项只在trial的`pieceHolds`上存在），求解后、账本装配之前从trial移走，不进`storedEnergy`、seed、CCD与接受检查；段诊断`retreatHolds`（项数）与`retreatHoldDissipation = grad E_hold(x1)·(x1−x0)`（J，账本关时NaN），`ledgerDissipation`只在有项的段加这一行（其余段逐位不变，按admissionEnergy与separationDriveWork的口径），`unifiedLedgerRows`加了这一行。
- 权重`w(t) = 1 − smoothstep(t/T)`（`fadeShare=1`：整个窗口平滑淡出，t=T时为0且一阶连续），段起点冻结。

### 参数与依据

默认`rate k = 250/s`、`duration T = 1.0s`、`fadeShare = 1.0`。依据是round的HD7扫描（`dynamics/scan.log`，43条，k取100至5000，T取0.2至1.0，fadeShare取0.5、0.75、1.0）与disc的同类扫描：

- k：产品段长h=1/240s下kh=1.04，隐式阻尼每个子步把刚体速度偏差缩到1/(1+kh)≈0.49，即一个子步量级拉回目标；E_hold是凸二次，隐式下无条件稳定（HD7里最大outer 5至11，没有拆分）。更大的k反而更差：保持同时阻碍了贴地恢复所需的质心上升，k越大恢复越慢、窗口结束时剩下的形变越多，淡出时球照样被弹起（round滑块50：k=2000、T=0.3时最高点抬升356mm，k=500、T=1.0时38mm，k=250、T=1.0时21mm）；再小（k=100、150）则释放第一帧的质心速度峰值变大（滑块50为2.06、1.82m/s，k=250为1.48m/s）。
- T与淡出：原估计的做法（满强度约200ms、窗口末淡出）不够。形变能衰减到10%在三档下只要0.03至0.28s（下表），但round是轻而有浮力的球（有效重力约1.4m/s²），满强度保持时它停在略扁的低能状态（高度比0.83至0.86、剩余储能0.03至0.07J），最后一段恢复要求质心再升约6cm，被保持挡住；窗口末较快淡出时它以约0.5m/s的速度完成这段恢复并飞起（k=500、T=0.3、fadeShare=0.5时滑块50最高点抬升180mm，T=0.6时退避后0.6s内为−26mm，但淡出后继续上升，1.14s时最高点高出静息133mm）。整个窗口平滑淡出、T=1.0s时三档都不弹起（最高点抬升0.7、20.9、2.6mm）。所以T按「形变能衰减到1%时权重仍≥0.5」取：round三档衰减到1%为1.43（滑块20，窗口下的球见下）、0.28、0.35s，disc三档衰减到10%为0.075至0.11s；T=1.0s时w(0.28)=0.82、w(0.35)=0.72、w(0.5)=0.5。滑块20的1.43s是因为那条在0.35s返回后被延迟窗口的E_sep压着（与P3-H的hd3-0同类，见限制），不是保持本身。
- 形状恢复变慢（报告）：disc高度回到0.95的时间与无保持之比为3.0、2.4、1.6（滑块20、50、80），round为18、14、5.9（0.92/0.05、0.83/0.058、0.64/0.108s；审查F3裁掉指向地面的V*后为12、10.5、5.9，即0.600、0.608、0.642s，见上节）。round变慢明显：保持期间它是逐渐鼓回来的（约0.3s内大部分储能已耗散，余下的圆度在淡出中恢复），而不是一下弹回原形。这是「只从大形变恢复、不引起位移」的直接代价：viscous的刚体模态阻尼无法区分「形状恢复本身需要的质心上升」和「弹飞」。需求方目检时请看这一点；若要更快恢复，可在产品侧改成只在质心速度超过某值时才起作用的死区形式，或让目标速度沿接触法向放开，这两者都不在本批。

## 门

`WorldTests.swift`新增HD7，HD2加0拆分判据（RA21），HD1的窗口改在0.45s抬起（见下）；审查后加HD7(e)(f)与HD8，(a)改用非均匀质量。四份WorldTests 148/148（`math/green*.log`，审查后重跑；本段下面的对照在审查前后相同）。与main（P3-H日志）逐行对照（`math/compare-green.log`）：146个旧门中143个逐行相同（非确定性哈希两份另有W2的哈希种子字段），变的是HD1（读数，见下）、HD4与HD6（只在舍入位：HD4的endOverlap在1e-12量级、deRigidAfter第8位，HD6(b)的coverageAtReturn末位与(c)一个残差的末几位，事件、帧号与判据全同）；HD2的输出行不变。

|门|内容|结果（`math/green-dh.log`）|
|---|---|---|
|HD7(a) 保持项|不对称速度场、非均匀质量（审查F5）下的项：能量与独立闭式、三条行的精确二次模型、耗散=∇E·Δx、去掉平移与转角后的形变位移、权重|能量相对误差≤1e-12，二次余项5.2e-18，形变位移的ΔE −1.1e-17（审查前均匀质量时−1.1e-18、−2.8e-18）；w(0,T/4,T/2,3T/4,T)=1、0.844、0.5、0.156、0|
|HD7(b) 释放（disc，重力，窗口压住不抬）|滑块20、50、80（q=0.300、0.600、0.831），开保持与关保持对照|见下表；全部成立|
|HD7(c) 账本|滑块50，从切换帧起0.1s，8、16、32、64子步|保持耗散行0.609、0.656、0.691、0.713J（差0.047、0.035、0.021，比1.35、1.63，收敛）；残差−0.532、−0.345、−0.207、−0.119J（逐级缩小，r(32)/r(64)=1.75）。残差与HD1 H3一样是释放的隐式Euler数值耗散（前渐近），所以不要求它小于行本身：漏记这一行时残差多出−D，为−1.14、−1.00、−0.90、−0.83J，每次加倍只缩小约1.1倍（RH24）；少记一半时为−0.84、−0.67、−0.55、−0.47J，比值1.16（RH25），都落在[1.5, 2.5]之外|
|HD7(d) 运动状态保持|零重力下以0.3m/s平移、2rad/s自转的disc被随它移动的窗口完全罩住，0.6s遮盖退避|退避时刻V=(0.300,0)、ω=1.97；其后0.1s内|ΔV|≤9.4e-16、|Δω|≤2.5e-4（1%门限）|
|HD7(e) 压扁退避（审查F4）|滑块100、亏空门限0.05、窗口压到0.12m直到6s|第375帧压扁退避，保持原因crush、第一段开始，最高点−5.0mm；关保持92.9mm|
|HD7(f) 下降中的窗口（审查F3）|滑块50、窗口0.2m/s下降到0.05m|V*y=−0.1005裁为0，高度0.95用时0.200s（停住时0.200s），最高点−4.41mm|
|HD8 round（审查F1）|round hd1-50（动态runner同一场景），退避后1.5s|最高点抬升2.39mm（≤15mm），末质心0.2344对起始0.2369m，高度0.95用时0.608s|
|HD2|加：滑出过程0拆分|0拆分（RA21下拆分1次）|
|HD1|窗口改在0.45s抬起|保持下disc留在窗口下恢复（不再被弹出窗口），原来的0.6s抬起使返回由重叠比决定（第84帧），RH1（去掉0.35s停留）不再变红；0.45s抬起后返回重新是第80帧，恰为停留满0.35s的第一帧，RH1在HD1变红。H3：动能峰值增加0.171J（原0.242），储能下降1.590J，残差8/16/32子步−0.471、−0.303、−0.177J（比1.71）|

HD7(b)的判据与读数（切换帧起1.2s）：

|滑块|保持：峰值速度|单帧质心位移（前两帧/其后最大）|其后峰值速度|最高点抬升|质心上升/自然上升|末态|高度0.95用时|关保持：峰值、最大位移、最高点抬升、高度0.95|
|---|---|---|---|---|---|---|---|---|
|20|0.390m/s|3.01、3.14/3.00mm|0.357|−4.4mm|41.2/45.6mm|静止（0.0014m/s），离静息质心≤6mm|0.125s|1.009m/s、8.39mm、27.8mm、0.042s|
|50|0.959|9.16、4.73/4.27|0.513|−4.4|85.8/90.3|0.0015m/s|0.200|1.801、14.61、88.3、0.083|
|80|1.979|24.41、5.94/4.11|0.493|−4.4|120.6/125.1|0.0020m/s|0.283|4.325、36.21、855.8、0.175|

门限：最高点抬升≤5mm、质心上升≤自然上升+5mm（自然上升=静息质心高度−切换时质心高度）、1.2s后静止且回到静息质心6mm内；从切换后第三帧起峰值速度≤1.5m/s、单帧位移≤5mm；前两帧各≤关保持对照同帧的0.8倍（或≤5mm）。前两帧单列的依据：这两帧里被压扁的disc离地重新鼓起，底部被地面挡住不能动，质心随顶部上升——这是形状恢复本身，刚体模态阻尼改变不了（disc滑块80在k=500、1000、2000下这一帧为20.8、18.9、16.5mm，几乎不随k变），它只能把这段上升的幅度留在自然上升之内（120.6<125.1mm）。暂定的1.5m/s与5mm在第三帧以后成立。另外检查：保持在切换帧第一个段开始、目标等于提交状态的刚体速度、窗口T后结束（第120帧±1）、关保持对照必须仍被弹起（最高点抬升≥20mm、峰值≥1m/s）、outer≤64。

## HD7前后对比（round动态，`dynamics/`）

本节的表是审查F3之前（`c60ac01`）的读数。F3之后在工作树（=`fbda959`的World.swift）上重跑的是`dynamics/*-review.*`：round hd1-20、50、80开保持的最高点抬升3.7、2.4、2.6mm，末质心高0.233、0.234、0.234m，高度0.95用时0.600、0.608、0.642s，质心峰值0.57、1.53、4.44m/s；notes hd1-50最高点−17.1mm、0.342s，donut hd1-50 −1.3mm、0.275s；round hd1-50关保持抬升1705mm（1.5s内）；T=0.3s时k=250、2000为73.1、334.0mm。HD2至HD6、两只round与完整3.5s的几条没有重跑。

P3-H的runner加`--hold`、`--asset`、`hd1pair-<s>`与质心读数（`HoldDynamicsMain.swift`，`run-hold-dynamics.sh`，任务`P3-HOLD-DYN`，`SOURCE_COMMIT=c60ac01`），`summarize-hold.py`写`summary.log`，`hd7-frames.py`给前几帧。关保持的三条（`dynamics/scan/results-hd1-*-off-round.ndjson`）复现P3-H：顶点速度峰值2.536、5.392、12.249m/s，单帧位移16.29、27.98、64.16mm（P3-H的算术平均质心），末质心1.344、1.323、1.981m，事件与1.x逐帧相同，与P3-H逐位相同。

|滑块|关保持（=P3-H）：质心峰值速度、最高点抬升、末质心高|开保持：质心峰值速度（第1/2/3帧）|单帧质心位移（第1/2/3帧）|最高点抬升（1.5s内）|末质心高（1.5s）|衰减到10%/1%|高度0.95|
|---|---|---|---|---|---|---|---|
|20|2.02m/s、696mm、1.34m|0.40/0.46/0.42，其后峰值0.68|2.7/3.8/3.6mm，其后最大5.7|0.7mm|0.139m|0.28/1.43s|0.92s|
|50|3.48、1135mm、1.32m|1.48/1.27/1.10|11.7/11.0/9.5mm|20.9mm|0.192m|0.067/0.28s|0.83s|
|80|7.82、1427mm、1.98m|4.44/1.98/1.20|45.3/20.2/11.1mm|2.6mm|0.234m|0.033/0.35s|0.64s|

round上1.5m/s与5mm/帧只在滑块20成立：滑块50、80的前几帧质心随顶部离地上升（自然上升约16cm与22cm，面积亏空0.06与0.63、储能2.8与32J），属于形状恢复本身，按上面disc的同一依据不作门限；它们的最高点抬升（21与2.6mm）与末质心（静息约0.237m）说明没有被弹飞。完整3.5s的三条（`*-full`）：事件为退避后在窗口抬起后返回（第95、285、339帧；P3-H是被弹出后在第115、143、191帧返回），与1.x逐帧相同，0次H2违规、0交叉、0拆分。

HD2至HD6的动态（hd2-100、hd3-0、hd4-0.9、hd4-1.2、hd5-40、hd6-cover、hd6-95，开保持）：事件与P3-H逐条相同，1.x逐帧对照与P3-H相同（hd6两条仍是HX2的预期差异，其余identical），0违规、0交叉、0拆分。

## 红控

新增（`tools/manual/RH23.py`至`RH29.py`，全部点名HD7）：

|红控|故障|单独运行|
|---|---|---|
|RH23|从不生成保持项（状态照常开始与提交）|HD7 FAIL（第一个保持段不存在）|
|RH24|保持耗散行不进ledgerDissipation|HD7(c) FAIL（残差−1.14、−1.00、−0.90、−0.83J，r(32)/r(64)=1.08）|
|RH25|耗散行记成势差E(x1)−E(x0)|HD7(c) FAIL（行少一半，残差−0.84至−0.47J，r(32)/r(64)=1.16）|
|RH26|目标取零刚体速度|HD7(a) FAIL（能量与闭式不符；(a)先失败，(d)没有运行到）|
|RH27|转动行不进Newton系统|HD7(a) FAIL（行数与二次模型）|
|RH28|权重不淡出|HD7(a) FAIL（w=1、1、1、1、0）|
|RH29|遮盖退避不开始保持|HD7(d) FAIL（第71帧遮盖退避但没有保持）|
|RH30|T缩短到0.3s（审查F1）|HD8 FAIL（抬升73.1mm）|
|RH31|k=2000/s、T=0.3s（审查F1的变异）|HD8 FAIL（抬升334.0mm）|
|RH32|压扁退避不开始保持（审查F4）|HD7(e) FAIL（第375帧压扁退避但没有保持）|
|RH33|平移份额用1/N（审查F5）|HD7(a) FAIL（能量与闭式不符）|
|RH34|触地球的目标保留指向地面的V*（审查F3）|HD7 FAIL（(b)滑块50的目标比较）|

登记修正（Newton批遗留，`newton-budget-impl-2026-09-25/math-i3/FULL-RUN.md`）：

- R83、R85：去掉W33，点名其余实际检出的门（R83：W8 W14 W15 W23 W26 W34 W35 W43 W45 W47 W49 W50；R85：W8 W14 W15 W23 W34 W43 W45 W46 W47 W49 W50）。全量里这些门都在G7之后的崩溃之前运行并FAIL。
- RN3：NB2 W50改为W1 W14 W15 W50（全量里W1至W51、G1至G6 FAIL后崩溃，NB2没有运行）。
- RA21：W61在默认上限64下已经不走舍入下限收敛（临时探针：全量WorldTests里这一分支只在W68走到两次、HD2走到一次），去掉它W61的工作量也逐位不变（各段outer最大23、总1306，绿与红相同），所以给W61加outer判据不能使它变红。HD2那一段不收敛而拆分（splits 0→1，W68只变读数末位），于是HD2加0拆分判据（P3-H README本来就报告HD2为0拆分），RA21改点名HD2。

`regen.sh`、`tools/registry.py`同步（`gate_override`加R83、R85、RA21，`n_rows`的RN3，`hold_rows`），重生311个diff（审查后加RH30至RH34为316个，其余12个只变hunk行号）：231上下文匹配、19重锚、11手工，与P3-H相同；旧304个中69逐字节相同、230只变hunk行号、5个上下文变而改动行相同（R33、RD31、RX17、RX5、RX9），改动行无一变化。`ledgerDissipation`为此保留原来的第一行，保持项写成续行。

单独验证（`SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1`，`math/named-only.log`，逐个日志在`math/named-only/`）：23个——新增7个、登记修正4个（RA21、R83、R85、RN3）、上下文变的5个、点名HD1或H2（读数被保持改变）的7个（RH1、RH3、RH6、RH13、RH14、RH18、RH22）——预定门全部FAIL。history里RH1有一行CHECK FAILED（窗口0.6s抬起时HD1的返回不由停留决定），改HD1后重跑。RH6的diff只变hunk行号。

## 补测（P3-H限制里的缺口，开保持，只报告）

|run|结果|
|---|---|
|notes hd1-50（HD1）|0.700s退避、2.358s返回（窗口抬起后），与1.x逐帧相同，0违规、0交叉、0拆分；释放：质心峰值1.27m/s（第1帧，其后0.77），单帧位移10.8/8.5/6.7mm，最高点抬升−17.6mm，衰减到10%/1% 0.05/0.17s；保持期间质心横移2.4cm（非凸外形恢复时对地面的侧向推力）；关保持对照被弹到1.22m（最高点抬升748mm）|
|notes hd1-80（HD7）|q=0.90、亏空0.68：峰值3.87m/s、42.9mm（第1帧），最高点抬升−17.7mm，末质心0.147m，与1.x相同，0交叉|
|donut hd1-50（HD1）|0.742s退避、2.425s返回，与1.x相同，0违规、0交叉、0拆分；峰值1.76m/s（第1帧，其后0.86），17.3/9.4/7.3mm，最高点抬升−14.3mm；关保持对照最高点抬升490mm、1次拆分|
|donut hd1-80（HD7）|峰值4.52m/s、54.1mm（第1帧），最高点抬升−2.3mm，与1.x相同，0交叉；218ms/帧|
|两只round hd1pair-50|同一窗口压住两只（间隙4h），第101帧同时退避（0到后层、1到前层，两球对excluded），第268、269帧先后返回；每帧层级原子（0违规）、0交叉、0拆分；两只的释放读数对称（峰值1.618、1.614m/s，13.3mm，最高点抬升−38mm），1.x对照只做单球所以没有|

问题（写进限制）：donut两条在返回之后（窗口抬起、球窗对延迟后加入）末质心横移到−0.17、+0.17m，发生在保持结束以后，与保持无关，没有细查；notes与donut的第一帧质心位移与round同类，是形状恢复。

## 限制与未决

- 形状恢复在round上明显变慢（审查F3之后高度0.95用时0.60至0.64s，无保持0.05至0.11s），见「独立审查F1至F5」的F2；合入前需要需求方目检决定是否接受，或改形式。
- round滑块50、80与notes、donut滑块80的切换后前几帧质心速度与位移超过1.5m/s与5mm（形状恢复本身）；硬门HD7在disc上按前两帧单列给门限，round的硬门HD8只查滑块50的弹起（抬升与末质心），不查前几帧的速度，滑块20、80只报告（滑块80单跑约40s）。
- F3只裁剪指向地面的分量；其它接触（别的球）方向上的V*照旧保持，本批没有这类夹具。
- 保持期间刚体运动被冻结约0.5s（权重≥0.5）：此时其它球或窗口推它，它像一个很重的球；自由下落中退避的球下落也被暂停（偏差g/k），本批没有这类夹具。
- 滑块20的round在0.35s返回时窗口仍压在球顶（窗口在0.65H），返回后延迟窗口的E_sep把它压住、侧推0.1m（P3-H hd3-0同类，「延迟而推不出去的窗口对」）；保持不结束于返回，所以这段仍被阻尼。
- 耗散行的残差只能查出与子步无关或量级相当的漏记（HD7(c)），更小的记账错误被释放的数值耗散盖住，与P3-H H3同一限制。
- 全量红控待编排者运行。

## 交编排者的全量红控（P3-HOLD-RED）

在本worktree根目录运行一行命令：

```
cd ~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-p3h-hold-2026-09-25 && D=data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3h-hold-2026-09-25/math && S=$(date +%Y%m%d-%H%M%S) && echo "P3-HOLD-RED start $S commit $(git rev-parse --short HEAD) output $D/full-red-P3-HOLD-RED-$S.log" && MATH_SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3hold-red-$S" JOBS=4 bash $D/run-math.sh 2>&1 | tee "$D/full-red-P3-HOLD-RED-$S.log"; echo "P3-HOLD-RED end $(date +%Y%m%d-%H%M%S)"
```

- 先跑绿门（KernelTests两后端、四份WorldTests、P3-M接触）约15分钟，再跑316个红控；每个红控一次编译（约75s）加一次完整WorldTests（148门，空载单跑约2.4分钟，HD7约27s、HD8约14s，四路并行会慢），JOBS=4估计约5.5小时（4.5至6.5小时）。
- 每个红控写`math/red-<名>.log`并往汇总追加一行；中断后可用`SKIP_GREEN=1 RED_LIST="..."`补跑。单独验证的日志已移到`math/named-only/`与`math/named-only-review/`，不会被覆盖。
- 预期：`compare-green.log`四份148/148，146个旧门中只有HD1、HD4、HD6变（同上），非确定性两份另有W2的哈希种子字段，新增HD7、HD8；316行都以`| ok`结尾。

## 复现

```
P=data/investigations/rehaul-2026-09/behavior-prototype; E=$P/phase3-p3h-hold-2026-09-25
for part in build world world-portable world-dh world-portable-dh; do bash $E/math/run-green.sh $part; done   # 约1.3、2、2、2、2分钟
python3 $E/math/compare-green.py
REGEN_OUT=$TMPDIR/balloon-v2-p3hold/regen bash $P/phase3-integration-bfd-2026-09-24/math/regen.sh   # 约7秒
SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RH23 RH24 RH25 RH26 RH27" bash $E/math/run-math.sh   # 每个约80秒
(cd $P && VECLIB_MAXIMUM_THREADS=1 WORLD_TESTS_ONLY="HD7 HD8" $TMPDIR/balloon-v2-p3hold/math/world-tests)   # 约27秒与14秒
SKIP_GREEN=1 NAMED_ONLY=1 JOBS=1 RED_LIST="RH30 RH31 RH32 RH33 RH34" bash $E/math/run-math.sh   # 审查F1至F5，每个约90秒
AFTER=1.5 SUFFIX=-review SOURCE_COMMIT=working-tree bash $E/dynamics/run-hold-dynamics.sh hd1-20 hd1-50 hd1-80 hd1-50:off hd1-50:250,0.3,1.0 hd1-50:2000,0.3,1.0 hd1-50:standard:notes hd1-50:standard:donut
AFTER=1.5 SOURCE_COMMIT=c60ac01 bash $E/dynamics/run-hold-dynamics.sh hd1-20 hd1-50 hd1-80 hd1-50:off   # 编译约1分钟，每条10至50秒
SKIP_BUILD=1 SOURCE_COMMIT=c60ac01 bash $E/dynamics/run-hold-dynamics.sh hd1-50:standard:notes hd1-80:standard:donut hd1pair-50
python3 $E/dynamics/summarize-hold.py; python3 $E/dynamics/hd7-frames.py $E/dynamics/results-hd1-*-standard-round.ndjson
```

## 文件

- `World.swift`：`WorldRetreatConfiguration.hold`，`WorldRetreatHold`、`WorldRetreatHoldState`、`WorldRetreatHoldTerm`，`WorldRetreat.holds`，`World.pieceHolds`、`retreatHoldTerms`、`addRetreatHoldTerms`，`advanceSegment`与`assemble`的接线，段诊断`retreatHolds`、`retreatHoldDissipation`，`ledgerDissipation`。
- `WorldTests.swift`：HD7与其夹具（`holdRelease`、`holdPressWorld`、`holdClosedForm`、`groundClipped`），HD8与`roundHoldRelease`，HD2的0拆分判据，HD1的抬起时刻，`unifiedLedgerRows`的新行。
- `math/`：`run-math.sh`、`run-green.sh`、`compare-green.py`（本批的拷贝）、四份绿门日志与`compare-green.log`、`named-only.log`与`named-only/`，审查后单跑的`named-only-review/`（RH23至RH34）。
- `dynamics/`：`HoldDynamicsMain.swift`、`run-hold-dynamics.sh`、`summarize-hold.py`、`hd7-frames.py`、`summary.log`与`results-*.ndjson`、`run-*.log`（最终运行），`scan.log`与`scan/`（参数扫描）。
