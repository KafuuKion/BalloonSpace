# SSF单SVG自动三态生成器与认证器的Swift移植

任务标识`SSF-SWIFT-PORT-2026-09-24`，2026-09-24，分支`claude/v2-ssf-swift-2026-09-24`，基点main`32e8405`。把决策274的源项散度流（SSF）三态生成器与独立认证器C1到C10从Python（`candidate-tri-state-reference-ssf-2026-09-23/scripts/`，第二轮及其审查修复版）移植为只依赖Foundation的Swift，放在data侧，为日后进balloonc做准备。没有改`Sources/`、`Resources/`、`balloonc`、data原型的`Kernel.swift`与`World.swift`，也没有改Python候选目录中的任何文件。

## 实现

`swift/`（九个文件，只`import Foundation`，不用Accelerate、线程、Dictionary遍历顺序或fma）：

- `SSFJSON.swift`：保序JSON值、解析与写出。对象键序保持输入顺序，整数保持整数，浮点用Swift最短往返表示（与Python`float.__repr__`同位数、同指数阈值），紧凑写出与`json.dump(separators=(',', ':'))`版式相同；读写`NaN`与`Infinity`与Python json模块一致（红控R2的伪sidecar含NaN）。
- `SSFMath.swift`：二维向量、鞋带面积与面积质心、smoothstep及其原函数、Gauss-Legendre节点（Newton迭代，升序，与`leggauss`同序）、部分选主元稠密LU、2×2对称特征值闭式、二维Umeyama相似拟合的闭式（中心化点集的复数最小二乘因子，与带反射修正的SVD解相同）。
- `SSFHoleBEM.swift`：外部Neumann孔流，对应`hole_bem.py`。直线面板上的单层势梯度与对数积分闭式、16点外层Gauss的Galerkin矩阵、自面板为0、LU求密度；孔顶点按`v_sim`运动，`hole_slip=flow`（R14）按`v_sim+τt`；奇偶规则判孔内点；第一轮均匀汇（R11对照）。
- `SSFShared.swift`：生成器与认证器共用的两样东西，资产的环描述`LoopInfo`与面积表（balloonc`AreaTableBuilder`的复刻，65样本、腔2e-3与喉道0.1容差）。Python同样由两边共享`areatable_replica.py`。
- `SSFGenerator.swift`：对应`ssf_generator.py`。`NormalInput`、逐孔`ρ_H_eff=max(ρ_H,ρ_tube(f))`、`SourceFlow`（结块相似混合、随相似缩放的窗坐标、固定步长RK4、净面积修正一次s_m）、`NeckFrameMap`（决定5颈框、侧翼规则、分段5点Gauss精确积分的h(u)、`rootwidth`第一轮颈框与`root_to_knot`红控）、写出资产与sidecar。只替换`keyframes.deflated`、`keyframes.max`与`areaTables`，其余字段原样沿用normal编译结果。诊断开关`--ignore-area-table`（批处理参数`diag_ignoreAreaTable`）在面积表失败时仍写出资产，sidecar记下被忽略的`diagnosticIgnoredAreaTableError`并在参数中标明，只用于查看被拒输入的几何，不是产品路径。
- `SSFCertifier.swift`：对应`ssf_certifier.py`，C1到C10全部判据与上报量（含`authorContribution`、`fieldsChangedVersusNormal`、放气与max逐三角面积比、外环面积比、结口rest比）。认证器不使用生成器的类型与代码，自己解析资产、自己重算`ρ_tube`、颈交界与决定5闭式映射；与生成器共享的只有`SSFJSON`、`SSFMath`与`SSFShared`，`scripts/build.sh`单独对不含生成器的文件集做一次类型检查以保证这一点。认证规则见下段。
- `SSFCertifierTests.swift`：认证器单元夹具，C3顶点对边CCD的线性退化分支、恒共线分支与二次分支，期望接触为闭式；`ssf selftest <out.json>`运行并写出结果，`port_checks.py review`把同一组夹具交给Python的`ccd_contacts`比较。
- `SSFFlowTests.swift`：`neumann_tests.py edge`的边法向速度检查（含F6、F8红控）与多孔薄壁算例N4的裸流，`annulus_tests.poisson_closure`（R1）。
- `main.swift`：命令行`ssf generate|certify|batch|certcases|edge|poisson|selftest`。

两种生成模式：默认的产品模式实施决策274登记的两处移植修正（见「两处修正」）；`--compat`（批处理`"mode":"compat"`）关掉这两处，逐项对应Python。

认证规则由调用方指定，不从被认证的sidecar读取：`product`（默认）的C5目标带用总孔份额（规则1），并要求每个孔的max孔比与认证器自己算出的ρ_H_eff之差小于1e-9（`C5.holeRatioExact`，规则2使两者在舍入级相等）；`compat`（`ssf certify --compat`，批处理与`certcases`的`"rules":"compat"`）逐项对应Python认证器，只供data侧等价性对照。两种规则下，sidecar若声明了与认证规则相反的移植规则（`params.port_totalHoleShare`，产品规则下还有`params.port_kappaFromCorrectedSm`），C5都判失败；没有这两个键的sidecar（Python生成）记为未声明，不因此失败。批处理默认用生成模式对应的规则，Swift与Python比较的地方全部用`compat`。Python脚本靠运行时打补丁注入的红控故障（R8的`RHO_A`与横向混合反向、R16去掉平移项、R17颈身轴向保持σ_n、R18的F6与F8）在Swift中是显式的`GenFaults`与`BEMFaults`字段，只供红控重放，产品路径不读。

没有移植的部分：`passive_report`（平流内点与包围盒网格sym(DΦ)，只上报，不参与任何门）、常数扫描与RK4阶数、边界元收敛这类Python批处理驱动、`neumann_tests.py`中与资产无关的裸算例（圆环、椭圆、C形孔等，只移植了`edge`与N4）、作图。

构建：`scripts/build.sh`，先以`swiftc -swift-version 6 -O -warnings-as-errors -typecheck`检查认证器在没有`SSFHoleBEM.swift`、`SSFGenerator.swift`时能单独成立，再编译九个文件到`$TMPDIR/ssf-swift-port/ssf`，不链接Accelerate。

269的raw与归一分离沿用Python的分工：生成器写出的max是raw几何（腔与逐三角面积目标读它），归一`X_mat=c+sqrt(A_N/A_raw)(X_raw-c)`由内核在fill>0.5时做；认证器C6的结块相似以主体比例`sqrt(A_M/A_N)`为基准，`authorContribution`按同一归一报告作者对root宽、NeckSpec轴长、结块与上颈的贡献。

复现（`$TMPDIR/ssf-swift-port`下的中间文件不入库，只有`results/`的汇总入库）：

1. `scripts/build.sh`；
2. `python3 scripts/python_reference_dump.py stagea $TMPDIR/ssf-swift-port/py`（阶段A全部输入的Python生成与认证，分开计时，不跑`passive_report`）、`... extra ... inputs/compiled/syn-twowindow*.balloonmesh`、`... cases ...`（原样运行`run_stage_a.part_red()`与`run_stage_c.main()`，包装`gen.generate`与`cert.certify`记录每次调用的输入、当时生效的模块补丁与Python证书，结果文件重定向到临时目录，不写候选目录）；
3. `scripts/rerun_all.sh`：构建，`port_checks.py jobs`写任务表，顺序运行全部Swift批处理（stagea-compat两遍、stagea-product、rule1、rule2、certify-pyassets、red-certcases、red-regen、edge、poisson、review、selftest、review-cross、dn）与`scripts/review_mutants.sh`的四个变异体，再由`port_checks.py stagea|cases|flow|review`写出`results/`中的`equivalence-stageA.json`、`product-rules.json`、`timing.json`、`equivalence-red.json`、`equivalence-flow.json`、`review-regressions.json`；
4. `python3 scripts/slip_sensitivity.py treble <treble> <sw/red-regen/g052> syn-ellhole5 <…> <g054> syn-chole <…> <g055>`写`results/r14-slip-sensitivity.json`。

## 等价性

门的定义（`port_checks.py`的`GATE`，写进`equivalence-stageA.json`与`equivalence-red.json`的`gateDefinition`）：对照模式、认证用`compat`规则下，同一输入的生成失败码相同；关键帧逐坐标差不超过1e-12m；除两关键帧与面积表外的字段逐项相等；sidecar数值相对差不超过1e-9；证书的判定（`failed`、`passedAll`、`passedAllWithC2`）逐项相同，证书中两边绝对值较大者超过1e-6的数值相对差不超过1e-6，其余数值（本应为0的舍入量）绝对差不超过1e-9，布尔与字符串叶子全等；整数叶子（取极值的下标、计数）列出但不作门；只在Swift证书中出现的键只允许C5的规则报告（`certRules`、`holeShareRule`、`sidecarRuleDeclaration`、`ruleDeclarationOK`、`holeRatioExactDev`、`holeRatioExactOK`）。带混沌故障的生成路径只比较接受或拒收：目前只有R14（字面Neumann流带切向滑移），依据是Python生成器自己在输入扰动±1e-15m时的max变化就大于Swift与Python之差（见「红控」与`r14-slip-sensitivity.json`），这类路径上逐坐标比较与失败码比较都没有意义；两边都拒收即过门。容差按「浮点舍入级差异之上留数个量级、远小于任何门的余量」取，不是需求给出的数。本节距离一律是逐坐标最大绝对差。

**阶段A（40个输入：七资产、5个新SVG、7个合成输入、21档颈长；`results/equivalence-stageA.json`，`gatePassed`为真）。** `syn-uarm`两边都以`neck_flanked`拒绝生成（细节数值相同）。其余39个：

- 关键帧：deflated与max逐坐标最大差1.55e-15m，面积表最大差1.0e-15m²，都在一到数个ulp。资产文件的结构、键序与数字版式与Python完全相同（逐token比较，版式差0处），差别只在部分数字的末位，所以没有一个文件逐字节相同，但若数值相同则字节也相同。
- sidecar（κ、s_m0、s_m、孔份额、ρ_tube、ρ_H_eff、净面积比、孔比、结块与颈框各量）：最大绝对差5.3e-14，最大相对差7.4e-14。
- 认证（`compat`规则）：Swift认证器对Swift生成的资产、以及对Python生成的资产，39个输入的判定都与Python证书逐项相同（全部C1到C10过、C2为正）。绝对值大于1e-6的数值最大相对差6.5e-9（Swift资产上`syn-ellhole25`的C6结块相似偏差，其值6.4e-6本身就是舍入量；Python资产上为1.7e-10）；绝对值不超过1e-6的量（孔位置偏差、设计映射偏差这类本应为0的舍入量）最大绝对差8.5e-12。整数差24处，都是取极值的下标：Swift资产上23处（C2的`NM.triangle`6处，无孔输入的max是精确相似，全部三角形的λ_min相同到舍入级，argmin由末位决定；C8的`designMapDevAt`17处，偏差本身是1e-14倍a1的舍入量，argmax无意义），Python资产上1处（`necksweep-L22.00`的`designMapDevAt`）；对应的极值本身相同。
- 参照自身：本机新跑的Python生成与已提交的`generated-assets/`逐字节相同，新跑证书与`results/stageA-default.json`逐项相同，说明对照基准就是决策274的归档结果。
- 确定性：Swift批处理跑两遍，全部资产、sidecar与证书逐字节相同。

差异来源（都是舍入级，没有发现放大）：numpy对数组求和用成对求和，Swift按下标顺序累加；边界元线性方程组numpy走LAPACK`gesv`，Swift用自写的部分选主元LU；均值坐标内点numpy用稠密矩阵乘，Swift按稀疏下标累加；2×2特征值、Umeyama用闭式代替LAPACK特征分解与SVD；Gauss-Legendre节点由Newton迭代求得；`log`、`atan2`、`exp`来自Darwin libm而numpy可能用自带的向量化实现。

**边界元单独核对（`results/equivalence-flow.json`）。** 八个有孔生成输入normal孔上的边法向速度检查，Swift与Python的RMS相对差不超过3.5e-12，判定相同：正确实现全过（2.6e-4到4.1e-3），F6（数据以c为中心）与F8（中点配置）全部拒收（F6最小为`syn-ellhole5`的1.19e-2，与Python同）。多孔薄壁算例N4的外环比：逐孔规则0.96777068755986（Python差8e-16），总份额规则1.09781295320362（差6e-16）。R1裸Poisson闭孔时间0.33509966800268176，与Python逐位相同。

## 两处修正

决策274登记、产品移植时实施的两条规则，在Swift默认模式中实施：

1. **多孔时ρ_tube的f取全部孔的总份额**（单孔不变）。认证器`product`规则的C5目标带同步采用总份额。
2. **κ按净面积修正后的s_m重算**：第一遍以`κ0=-ln(ρ_H_eff)/s0`积到s0求出s_m，第二遍以`κ=-ln(ρ_H_eff)/s_m`积到s_m。Python的κ是修正前的，孔比实为`ρ_H_eff^(s_m/s0)`。认证器`product`规则要求孔比与ρ_H_eff之差小于1e-9（`C5.holeRatioExact`）。C5目标带与C7孔律的容差都是0.005，而规则2对孔比的改变最多2.4e-4（薄环），所以只靠这两条分辨不出规则2是否生效：审查的故障注入（规则2分支只改κ的声明、积分仍用κ0）在C7的孔律下全过，只有`holeRatioExact`把它拒收（见「审查与修复」S3）。

分开量化（`results/product-rules.json`，与对照模式相比）：

- 规则1单独：现有阶段A的全部有孔输入（treble、donut、new-glasses、syn-chole、两个椭圆孔、偏心孔、薄环）上输出与对照模式逐字节相同。原因是现有多孔输入只有new-glasses，其两孔总份额0.196，ρ_tube(0.196)=0.297仍低于ρ_H=0.72。设计值ρ_H下规则1要起作用需总孔份额大于0.7213，只有N4类多孔薄壁：裸流外环比由0.9678变为1.0978（上一节）。
- 规则1在薄壁资产上：本目录做了两个多孔薄壁输入`syn-twowindow`（两孔份额0.388，总0.775）与`syn-twowindow-b`（0.372，总0.744），见`scripts/make_twowindow.py`与`inputs/`。balloonc给它们的normal网格只有5个与7个内点（188与208个三角形），两种模式下都在面积表处拒绝生成（区域s0，对照模式第33样本、相对回落0.0052与0.0028，产品模式第34与45样本，Swift与Python对照模式的失败位置与回落值相同）。用诊断开关`--ignore-area-table`照样写出资产再认证（`results/review-regressions.json`的`twoWindowDiagnostic`），被拒不只因面积表：产品模式下`syn-twowindow`的N→M路径有5个三角形翻转（最小-98.0mm²）、7处自接触，结块相似偏差1.2e-3超过1e-3，失败C1、C3、C4、C6；`syn-twowindow-b`有6个三角形翻转（最小-57.7mm²），失败C1、C4。对照模式同样翻转并自接触。所以这两个输入的max几何本身不合格，稀疏网格上的薄壁是主要原因，不能把拒绝只归于第一个孔驱动扇区划分。它们上规则1的资产层面效果是C10外环面积比：`syn-twowindow`由逐孔规则的0.947（C10失败，正是决策274预言的外环收缩）变为总份额规则的1.089，`syn-twowindow-b`由0.977变为1.102。
- 规则1经认证的资产演示：新做厚壁双孔输入`syn-twoport`（两孔份额0.174，总0.348，155个内点、504个三角形），ρ_tube逐孔0.24、总份额0.560。设计值ρ_H=0.72下规则1无作用，产品与对照模式都全过；把ρ_H降到0.45（非设计值，只为让ρ_tube(总)高于ρ_H）后，产品模式ρ_H_eff=0.5597，孔比0.559664，C1到C10全过、C2为正，外环面积比1.319；对照模式ρ_H_eff=0.45，孔比0.450238，也全过，外环面积比1.281。两者在对方规则下都被C5拒收（目标带与规则声明），Python认证器对这两个资产的判定与Swift`compat`规则相同。new-glasses在ρ_H=0.2下（总份额ρ_tube=0.297）规则1也起作用，但孔比低于0.36时孔缩成缝，所有变体都因C5缝隙警告被拒，不能作演示。
- 单条规则的认证：规则1单独（对照生成加总份额）按`product`规则认证，9个可生成的有孔输入全部只以C5失败，因为缺了规则2，孔比与ρ_H_eff差5e-6到2.4e-4；规则2单独按`compat`规则认证全过。这正是认证规则把两条修正当作一体的表现，单条规则的资产不是产品资产。
- 规则2单独与两条规则合用结果相同（现有输入上规则1无作用）：只改变有孔输入的max关键帧，放气关键帧不变。孔比由`ρ_H_eff^(s_m/s0)`变为`ρ_H_eff`到2e-14以内（`product-rules.json`的`rule2Criterion`：产品模式9个有孔输入最大差1.9e-14，对照模式在全部9个上差5e-6到2.4e-4）：treble 0.720012→0.720000、donut 0.720017→0.720000、new-glasses两孔0.720057→0.720000、syn-chole 0.719900→0.720000、两个椭圆孔与偏心孔0.720005左右→0.720000、薄环0.918955→0.918713（目标0.9187130）。max顶点最大位移：薄环0.040mm（外环0.033mm），syn-chole 0.0054mm，new-glasses 0.0018mm，其余不超过0.0004mm。净面积比不变（1.7248444，薄环1.7248377→1.7248386）。外环面积比变化不超过2e-4（薄环1.07606→1.07587）。C1弦最小三角与C2余量的相对变化不超过0.1%（最大为薄环N→M的C1由13.525降到13.520mm²、C2由0.5600降到0.5597，以及syn-chole N→M的C2由0.4729到0.4730）。
- 产品模式（两条合用、`product`规则认证）下阶段A的39个可生成输入与`syn-twoport`认证全过、C2全为正，31个无孔输入与对照模式逐字节相同；`syn-uarm`仍按设计`neck_flanked`，两个薄壁双孔输入在面积表处拒绝生成。`syn-twoport`在设计值ρ_H下只有规则2起作用：孔比0.720121→0.720000，max顶点最大位移0.0061mm。

## 红控

Python候选的红控R2到R20（`run_stage_a.part_red`，含R16与R18所用的8个基线生成）与阶段C（七个legacy三态、11个局部编辑样本的16次认证、R7三例）原样运行时共发生150次认证与106次生成，全部被记录（`results/equivalence-red.json`按R编号分组）。

- **认证器判定：** Swift认证器（`compat`规则）对这150个保存下来的资产（连同当时的sidecar、模式、reference与sigma_b）给出的`failed`、`passedAll`与`passedAllWithC2`全部与Python相同，150个证书全部过门（`equivalence-red.json`的`certGatePassed`）。各组：R2 2、R3 1、R4 1、R5 1、R6 10、R8 24、R9 1、R10 1、R11 10、R12 2、R13 5、R14 4、R15 10、R16 8、R17 6、R18 16、R19 2、R20 12、基线8、阶段C legacy与编辑23、R7三例（含弦中段翻转）。绝对值大于1e-6的数值最大相对差1.8e-8（c059的C5孔位置偏差`dev_mm`）；其余本应为0的量最大绝对差4.0e-12（c046的同一量；若把相对差分母下限取1e-9，这一处读作0.004，那只是舍入量相对1e-9的比，不是差异）；整数差3处，两处是R9、R10线性变换下λ_min全部相等时的argmin下标，一处是R7「孔缩成一点」中C1非正三角计数46对45（孔缩成一点时部分三角形的弦最小值恰为0，符号由舍入决定），判定都不受影响。
- **带故障的重新生成：** 106次生成用Swift按记录的参数与故障（`rho_A`=1.3、横向混合反向、σ_neck=σ_n、第一轮颈框、无汇、ρ_H=1、均匀汇、无ρ_tube、字面切向滑移、root到knot过渡、侧翼规则关闭、去掉平移项、颈身轴向σ_n、F6、F8）重生成并认证。R14以外的102次的关键帧与Python逐坐标差不超过1.7e-15m，判定与失败码相同；R6、R12、R13、R16、R17、R18、R19等由生成器故障驱动的红控都在Swift中复现了原结论。R14（字面Neumann流带切向滑移，红控本身要证明它不可用）的4次按门的定义只比较接受或拒收，4次两边都拒收，`regenGatePassed`为真：treble与donut两边判定相同（treble关键帧差6.9e-15m）；`syn-ellhole5`的max逐坐标差8.0mm，Swift拒收C1、C3、C5，Python拒收C1、C3、C5、C7、C8；`syn-chole`Swift在面积表处拒绝生成，Python生成后拒收C1、C3、C5、C6、C7、C8。`scripts/slip_sensitivity.py`把Python自己的normal坐标扰动±1e-15m再生成，max逐坐标变化`syn-ellhole5`为8.0mm、`syn-chole`为88mm、treble为4.7e-14m（逐顶点欧氏距离依次为10.3mm、117mm、4.8e-14m，附在同一文件）：切向滑移使固定孔环顶点聚集，这条路径对末位扰动是混沌的，Swift与Python的差异与这一敏感性同量级，两边都拒收，结论「字面流不可用」不变。
- **R1与R18：** 见「等价性」中边界元一段，结论与Python相同。
- **记录的红控没有覆盖的认证器路径（`review-regressions.json`）：** CCD的线性、共线与二次分支由`ssf selftest`的5个闭式夹具覆盖，Swift与Python的`ccd_contacts`给出相同接触；C5缝隙判据在new-glasses降ρ_H的探针上两侧都有样本（ρ_H 0.2与0.35触发、0.4与0.45不触发）；C3的D→N分支由两个手改夹具覆盖（`dn-round-v24`有1处、`dn-bunny-v24`有3处D→N接触，N→M接触为0），Swift与Python都以C1、C3、C8、C9拒收、证书过门。`scripts/review_mutants.sh`的四个变异体全部被发现：C5缝隙阈值0.6改0.1在4个认证上改变判定；CCD去掉线性根使`linear_cross`夹具失败；C3忽略D→N接触使两个D→N夹具的C3由拒收变为通过（在记录的150个认证上无一变化，与审查所见相同）；生成器去掉规则2在9个可生成的有孔输入上全部被`holeRatioExact`拒收，而这9个的C7全部通过。

## 性能

`results/timing.json`，单线程，同一台Apple M5（macOS 26.5.1），各自顺序运行。Python阶段A跑于16:06（load average约15到20）；表中Swift阶段A是本轮修复后19:28的重跑（load average约30到36），其它轨道同时在跑。修复前16:33的Swift运行（同一数值代码，load average约17到24）生成合计25.15s、认证1.88s，倍数5.5与7.3；两次Swift运行相差2.6倍，说明机器上的争用而不是负载平均值决定了计时，只能作量级对比。

| 输入 | 个数 | Python生成s | Swift生成s | 倍数 | Python认证s | Swift认证s | 倍数 |
|---|---|---|---|---|---|---|---|
| 无孔 | 31 | 6.00 | 0.24 | 24.9 | 9.29 | 0.47 | 19.6 |
| 有孔 | 8 | 131.62 | 9.45 | 13.9 | 4.32 | 0.32 | 13.5 |
| 合计 | 39 | 137.61 | 9.69 | 14.2 | 13.62 | 0.79 | 17.2 |

单个输入（Python对Swift）：round生成0.117对0.010s、认证0.212对0.017s；treble生成12.24对0.91s；donut 11.06对0.83s；new-glasses（两孔96面板）34.7对3.4s；syn-chole 10.6对0.91s；syn-thinring 16.5对0.81s。有孔输入的时间几乎全在每个RK4子步重解的稠密边界元（240步×4子步×2遍=1920次，每次组装16个Gauss点的面板对并做一次LU）。红控整轮Python为1086s（load average 50到67），本轮Swift重生成106次197s、认证150次7.7s，负载不同，不作倍数比较。

## 进balloonc的接口建议

以下是建议，没有实施；是否与何时接入由编排者决定（见返回的待裁决事项）。

1. **位置与依赖。** 生成器与认证器进`Sources/BalloonMeshKit`（与`KeyframeGenerator`、`AreaTableBuilder`同层），只依赖Foundation与BalloonCore的值类型，不进BalloonCore运行时，也不链接Accelerate，保持开发指引3.1的无GUI与可移植边界。data侧的`SSFJSON`只为读写Python口径的资产与sidecar而存在，进balloonc后改用现有`BalloonMeshAsset`的Codable与`Vector2`，本目录的`V2`、`Panel`等换成BalloonCore已有类型即可，数值代码不变。
2. **管线顺序。** 现在`MeshPipeline.build`是「划分 → legacy三帧 → 面积表 → 三角化」。SSF需要normal的内点、三角形与均值坐标权重（结块相似与C1读它们），所以顺序要改为「划分 → 三角化 → SSF三帧（deflated为颈框映射，max为Neumann流）→ `AreaTableBuilder.build` → 认证器」，面积表直接用Swift原版，去掉Python复刻。认证不过即编译失败并报出失败的门与位置，不回退到legacy，也不修补（设计3.5）。`syn-twohole`现在失败在legacy三帧的面积表单调性上，换成SSF后这一步不再经过legacy三帧，是否能过要在接入时实测；本目录的两个多孔薄壁输入在SSF三帧上被面积表拒绝，忽略面积表后还有三角形翻转与自接触（见「两处修正」），多孔薄壁输入的分区与网格密度需要单独处理。
3. **API形状。** 建议`SSFTriState.generate(plan: RegionPlan, interior: InteriorMesh, law: LatexLaw) throws -> (Keyframes, SSFReport)`与`SSFCertifier.certify(asset: BalloonMeshAsset, mode: .generator(SSFReport) | .manual, reference: BalloonMeshAsset?) -> SSFCertificate`。`SSFReport`承载本目录sidecar中的量（κ、s_m、ρ_H_eff、颈框u_J、a1等），供认证器C5、C7、C8读取声明值；它写进balloonc的`--report`报告，不进`.balloonmesh`，格式与字段语义不变。认证器的规则（总孔份额、孔比精确等于ρ_H_eff）写死在balloonc认证器里，不从`SSFReport`读取，报告里声明的规则与之相反时认证失败；本目录的`compat`规则不进balloonc。
4. **常数。** ρ_A、σ_b、σ_neck由`LatexLaw.calibrated`与资产λ字段导出，ρ_H=0.72（Q55）、σ_n=0.98、β_J=1.3、L_b=1.5×2a1、L_k=h_k、χ窗1.5、RK4 240步、边界元子面板1是全局常数，不读逐形状覆盖；两处产品规则（总孔份额、κ用修正后s_m）是唯一实现，不做开关，本目录的`compat`模式只留在data侧作等价性对照。C5与C7的0.005容差分辨不出规则2是否生效（规则2最多改变孔比2.4e-4），唯一实现之后守住规则2的是认证器的`holeRatioExact`（孔比与ρ_H_eff差小于1e-9），进balloonc时连同本目录`rule2drop`变异体一起作为单元测试保留。`GenFaults`与`BEMFaults`只用于红控重放，不进产品代码；balloonc的红控改为单元测试里构造的错误输入，包括本目录的D→N自接触夹具。
5. **手动三态。** 认证器的`manual`模式（C1、C3到C6，C5只要求孔面积为正，C6只门控气嘴身份、顺序与轴）可以直接作为用户手动编辑三态的准入检查，与自动生成共用一份代码。
6. **确定性与移植。** 本实现不用线程、字典遍历、fma，求和顺序固定，同机两次运行逐字节相同；`log`、`atan2`、`exp`、`cos`来自平台libm，跨CPU架构或Windows上的逐位一致没有测，不能承诺。若产品要求跨平台逐位一致，需要自带这几个函数的实现，这是单独的工作。
7. **成本。** 有孔输入的成本来自每个RK4子步重解的稠密边界元（48到96个面板、1920次求解），见「性能」。进balloonc后是离线编译成本，不在运行时；若嫌慢，单孔时孔多边形在流中精确保持相似，Galerkin矩阵在相似变换下不变，可只分解一次（会改变舍入级结果，需要重做本等价性门）。

## 限制

1. 等价性只在本机（Apple M5、macOS 26、Swift 6.3.3、Python 3.14.6、numpy 2.5.1）上测，范围是阶段A的40个输入、两个新增薄壁双孔输入、Python红控与阶段C记录下来的全部认证与生成调用；常数扫描的各档与RK4、边界元收敛批处理没有在Swift中重跑。
2. 没有移植`passive_report`（平流内点、sym(DΦ)网格）与作图；它们只上报，不影响任何门。
3. 两处产品修正只在data侧实施与量化，balloonc、`Resources/meshes`与动态都没有接入或重跑；规则2改变了有孔资产的max关键帧（不超过0.04mm），有限阶段B的动态结果是按Python口径资产跑的，没有用产品口径资产重跑。
4. 三个双孔输入（`syn-twowindow`、`syn-twowindow-b`、`syn-twoport`）由主checkout中2026-09-20构建的balloonc编译（该构建之后balloonc只有无装饰分支与注释的改动，本输入带结口装饰），只用来检验规则1，不代表它们是合理的气球形状；它们的放气与动态没有目检。
5. 规则1经认证的资产层面演示只在降低的ρ_H（`syn-twoport`的0.45）下成立。设计值ρ_H=0.72下规则1要起作用需总孔份额大于0.7213，只能是薄壁，现有两个薄壁输入的normal网格只有5个内点，在SSF三帧上面积表失败、忽略面积表后N→M三角形翻转并自接触，设计值下没有经认证的规则1资产；那里的证据只有裸流N4与诊断资产的C10外环面积比。
6. 计时在其它轨道并发运行、负载很高的机器上测得，只能作量级对比，不能当产品编译时间。
7. 跨CPU架构与Windows上的逐位一致未测。
8. 认证器的D→N自接触只由两个手改的夹具（round与bunny各移一个放气顶点）检验，不是生成器会产生的故障形态；它们同时触发C1、C8、C9，只证明C3的D→N分支接进了判定。


## 审查与修复

独立审查与对抗核验确认的六条问题（2026-09-24），逐条处理如下。修复前的分支顶是编排者保存的未验证WIP提交`4867920`（上一个修复agent因会话额度中断留下的改动：`SSFShared.swift`、`SSFCertifierTests.swift`、`--ignore-area-table`、`selftest`、按sidecar解析C5孔份额规则、`port_checks.py`的门字段与`review`子命令）；本轮在它之上继续，没有丢弃其中的提交。

1. **S1（major）分支顶是未验证的WIP，README与多数结果不再对应代码。** 用当前源码重建，`scripts/rerun_all.sh`重跑了全部Swift批处理、四个变异体与`port_checks.py stagea|cases|flow|review`，`results/`下七个文件全部由本轮代码重新生成（`r14-slip-sensitivity.json`由`slip_sensitivity.py`重跑）。README的「实现」「复现」「等价性」「两处修正」「红控」按新结果与九个源文件改写，写明`SSFShared.swift`、`SSFCertifierTests.swift`、`selftest`、`--ignore-area-table`与认证规则。`SSFCertifierTests.swift`文件头中不存在的`port_checks.py selftest`改为实际入口（`ssf selftest`与`port_checks.py review`）。验证：`build.sh`（含认证器单独类型检查）通过，`selftest`通过；阶段A门`gatePassed`为真（39个输入关键帧差1.55e-15m、证书判定全同、两遍逐字节相同）；150个记录认证判定全同、证书全部过门，绝对值大于1e-6的数值最大相对差1.84e-8，与审查自己的重算相同；106次重生成过门；产品模式40个输入全过、C2为正。结论与WIP之前相同，现在每个结果文件都由当前提交的代码产生。
2. **S2（major）没有经认证的资产证明规则1，且README把双窗失败只归于面积表。** 「两处修正」规则1一段改正：两个薄壁双孔输入忽略面积表后，产品模式还有N→M三角形翻转、自接触与结块相似超限，且normal只有5个内点；资产层面的规则1证据写明C10外环面积比。另新做了厚壁双孔输入`syn-twoport`，在降低的ρ_H=0.45下产品模式C1到C10全过，规则1在资产层面得到经认证的演示。验证：`review-regressions.json`的`rule1AssetLevel.twoport-rh0.45.certifiedDemonstration`为真，产品资产ρ_H_eff=0.5597、外环面积比1.319，对照资产0.45、1.281，两者各自规则下全过、在对方规则下被C5拒收，Python认证器判定相同。设计值ρ_H下仍没有经认证的规则1资产，写入「限制」第5条。
3. **S3（major）认证器分辨不出规则2被悄悄去掉。** 产品规则的C5新增`holeRatioExact`：每个孔的max孔比与认证器自己算出的ρ_H_eff之差须小于1e-9；`port_checks.py`的`rule2Criterion`同时写进`product-rules.json`。`scripts/review_mutants.sh`新增生成器变异体`rule2drop`（规则2分支只改κ声明、积分仍用κ0，即审查的故障注入）。README写明C5与C7的0.005容差分辨不出规则2。验证：`rule2drop`在9个可生成的有孔输入上全部以C5（`holeRatioExact`，差5e-6到2.4e-4）拒收，这9个的C7全部通过；正确实现的产品资产差不超过1.9e-14。阶段A产品模式40个输入在新判据下仍全过。
4. **S4（major）C3的D→N接触分支没有任何测试。** `port_checks.py`新增两个D→N自接触夹具`dn-round-v24`与`dn-bunny-v24`：取Python阶段A的round与bunny资产，把deflated第24个顶点移到对侧第72个顶点外侧（离放气形心再远出10%），其D→N路径穿过身体。Swift（compat规则）与Python认证器都须以C3拒收且`contactsDN>0`；变异体`c3dn`（C3判定忽略D→N接触）在这两个夹具上必须被发现。验证：两个夹具在Swift与Python上都以C1、C3、C8、C9拒收，D→N接触1处与3处、N→M接触0处，证书过门；`c3dn`变异体使两个夹具的C3由拒收变为通过（记录的150个认证上无一变化），被发现。
5. **S5（minor）认证器从被认证的sidecar取C5孔份额规则。** 改为调用方指定的`rules`（`product`默认，`compat`须显式给出），不再读sidecar决定规则；sidecar声明的移植规则与认证规则相反时C5失败（`ruleDeclarationOK`）。接口建议第3、4条写明balloonc中规则写死、`compat`不进balloonc。验证：review资产按各自生成模式认证，`certifierRules`记录每个证书的规则；对照生成加总份额的变体在`compat`规则下以`ruleDeclarationOK`为假拒收，其余声明一致的全部为真。记录的红控与阶段A交叉认证全部显式用`compat`，判定不变。
6. **S6（minor）R14对等价门的例外是事后加的，README混用两种距离。** 门的定义写明带混沌故障的生成路径（R14字面切向滑移）只比较接受或拒收，并以Python自身±1e-15m扰动的结果为依据；`port_checks.py cases`按这一定义给出`regenGatePassed`。距离统一为逐坐标最大绝对差（`equivalence-red.json`与`r14-slip-sensitivity.json`的`*_maxAbs_m`），逐顶点欧氏距离只作为`*_maxNorm_m`附列。验证：`equivalence-red.json`的`regenGatePassed`为真，R14四次两边都拒收；`syn-ellhole5`的Swift与Python逐坐标差8.0mm，Python自扰动8.0mm（逐顶点欧氏距离9.2mm与10.3mm），`syn-chole`自扰动88mm。

## SSF-Q67批的改动（2026-09-25）

见`ssf-q67-2026-09-25/README.md`。`SSFGenerator.swift`新增参数`lambda_fraction`（默认0.995）、`neck_max`（默认开，写`maxNeckDisplacement`）、`rest_edges`（默认`deflated`）；`SSFCertifier.swift`的C5、C6、C7、C8改读`M_SSF`并取设计默认的颈框常数与分数（`CertOptions.lambdaFraction`、`neckMax`，命令行`--lambda-fraction`、`--no-neck-max`），新文件`SSFNeckChecks.swift`为C11与C12，`scripts/build.sh`把它编进认证器的单独类型检查。对照模式下与Python候选的逐项一致由`ssf-q67-2026-09-25/scripts/equivalence.py`按本目录的门重做（阶段A的40个输入）。本目录`results/`中的结果是决策274第二轮代码的归档，没有重跑；`lambda_fraction=0.985, neck_max=false, rest_edges=normal`与`--lambda-fraction 0.985 --no-neck-max`重现第二轮的生成与认证口径。
