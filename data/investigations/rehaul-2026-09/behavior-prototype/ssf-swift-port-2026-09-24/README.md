# SSF单SVG自动三态生成器与认证器的Swift移植

任务标识`SSF-SWIFT-PORT-2026-09-24`，2026-09-24，分支`claude/v2-ssf-swift-2026-09-24`，基点main`32e8405`。把决策274的源项散度流（SSF）三态生成器与独立认证器C1到C10从Python（`candidate-tri-state-reference-ssf-2026-09-23/scripts/`，第二轮及其审查修复版）移植为只依赖Foundation的Swift，放在data侧，为日后进balloonc做准备。没有改`Sources/`、`Resources/`、`balloonc`、data原型的`Kernel.swift`与`World.swift`，也没有改Python候选目录中的任何文件。

## 实现

`swift/`（七个文件，只`import Foundation`，不用Accelerate、线程、Dictionary遍历顺序或fma）：

- `SSFJSON.swift`：保序JSON值、解析与写出。对象键序保持输入顺序，整数保持整数，浮点用Swift最短往返表示（与Python`float.__repr__`同位数、同指数阈值），紧凑写出与`json.dump(separators=(',', ':'))`版式相同；读写`NaN`与`Infinity`与Python json模块一致（红控R2的伪sidecar含NaN）。
- `SSFMath.swift`：二维向量、鞋带面积与面积质心、smoothstep及其原函数、Gauss-Legendre节点（Newton迭代，升序，与`leggauss`同序）、部分选主元稠密LU、2×2对称特征值闭式、二维Umeyama相似拟合的闭式（中心化点集的复数最小二乘因子，与带反射修正的SVD解相同）。
- `SSFHoleBEM.swift`：外部Neumann孔流，对应`hole_bem.py`。直线面板上的单层势梯度与对数积分闭式、16点外层Gauss的Galerkin矩阵、自面板为0、LU求密度；孔顶点按`v_sim`运动，`hole_slip=flow`（R14）按`v_sim+τt`；奇偶规则判孔内点；第一轮均匀汇（R11对照）。
- `SSFGenerator.swift`：对应`ssf_generator.py`。`NormalInput`、逐孔`ρ_H_eff=max(ρ_H,ρ_tube(f))`、`SourceFlow`（结块相似混合、随相似缩放的窗坐标、固定步长RK4、净面积修正一次s_m）、`NeckFrameMap`（决定5颈框、侧翼规则、分段5点Gauss精确积分的h(u)、`rootwidth`第一轮颈框与`root_to_knot`红控）、面积表（balloonc`AreaTableBuilder`的复刻，65样本、腔2e-3与喉道0.1容差）、写出资产与sidecar。只替换`keyframes.deflated`、`keyframes.max`与`areaTables`，其余字段原样沿用normal编译结果。
- `SSFCertifier.swift`：对应`ssf_certifier.py`，C1到C10全部判据与上报量（含`authorContribution`、`fieldsChangedVersusNormal`、放气与max逐三角面积比、外环面积比、结口rest比）。认证器不使用生成器的类型与代码，自己解析资产、自己重算`ρ_tube`、颈交界与决定5闭式映射；与生成器共享的只有JSON读取、`SSFMath`与面积表复刻（Python同样共享`areatable_replica.py`）。
- `SSFFlowTests.swift`：`neumann_tests.py edge`的边法向速度检查（含F6、F8红控）与多孔薄壁算例N4的裸流，`annulus_tests.poisson_closure`（R1）。
- `main.swift`：命令行`ssf generate|certify|batch|certcases|edge|poisson`。

两种模式：默认的产品模式实施决策274登记的两处移植修正（见「两处修正」）；`--compat`（批处理`"mode":"compat"`）关掉这两处，逐项对应Python。认证器对应地有`totalHoleShare`开关（产品规则1下C5目标带用总孔份额）。Python脚本靠运行时打补丁注入的红控故障（R8的`RHO_A`与横向混合反向、R16去掉平移项、R17颈身轴向保持σ_n、R18的F6与F8）在Swift中是显式的`GenFaults`与`BEMFaults`字段，只供红控重放，产品路径不读。

没有移植的部分：`passive_report`（平流内点与包围盒网格sym(DΦ)，只上报，不参与任何门）、常数扫描与RK4阶数、边界元收敛这类Python批处理驱动、`neumann_tests.py`中与资产无关的裸算例（圆环、椭圆、C形孔等，只移植了`edge`与N4）、作图。

构建：`scripts/build.sh`，即`swiftc -swift-version 6 -O -warnings-as-errors`编译七个文件到`$TMPDIR/ssf-swift-port/ssf`，不链接Accelerate。

269的raw与归一分离沿用Python的分工：生成器写出的max是raw几何（腔与逐三角面积目标读它），归一`X_mat=c+sqrt(A_N/A_raw)(X_raw-c)`由内核在fill>0.5时做；认证器C6的结块相似以主体比例`sqrt(A_M/A_N)`为基准，`authorContribution`按同一归一报告作者对root宽、NeckSpec轴长、结块与上颈的贡献。

复现（`$TMPDIR/ssf-swift-port`下的中间文件不入库，只有`results/`的汇总入库）：

1. `scripts/build.sh`；
2. `python3 scripts/python_reference_dump.py stagea $TMPDIR/ssf-swift-port/py`（阶段A全部输入的Python生成与认证，分开计时，不跑`passive_report`）、`... extra ... inputs/compiled/syn-twowindow*.balloonmesh`、`... cases ...`（原样运行`run_stage_a.part_red()`与`run_stage_c.main()`，包装`gen.generate`与`cert.certify`记录每次调用的输入、当时生效的模块补丁与Python证书，结果文件重定向到临时目录，不写候选目录）；
3. `python3 scripts/port_checks.py jobs $TMPDIR/ssf-swift-port`，然后按`scripts/port_checks.py`文件头的布局运行`ssf batch`与`ssf certcases`（stagea-compat两遍、stagea-product、rule1、rule2、certify-pyassets、red-certcases、red-regen）与`ssf edge`、`ssf poisson`；
4. `python3 scripts/port_checks.py stagea|cases|flow $TMPDIR/ssf-swift-port`写出`results/equivalence-stageA.json`、`product-rules.json`、`timing.json`、`equivalence-red.json`、`equivalence-flow.json`；`scripts/slip_sensitivity.py`写`results/r14-slip-sensitivity.json`。

## 等价性

门的定义：对照模式下，同一输入的生成失败码相同；关键帧逐顶点差不超过1e-12m；除两关键帧与面积表外的字段逐项相等；sidecar数值相对差不超过1e-9；证书的判定（`failed`、`passedAll`、`passedAllWithC2`）逐项相同，证书中绝对值大于1e-6的数值相对差不超过1e-6。容差按「浮点舍入级差异之上留数个量级、远小于任何门的余量」取，不是需求给出的数。

**阶段A（40个输入：七资产、5个新SVG、7个合成输入、21档颈长）。** `syn-uarm`两边都以`neck_flanked`拒绝生成（细节数值相同）。其余39个：

- 关键帧：deflated与max逐坐标最大差1.55e-15m，面积表最大差1.0e-15m²，都在一到数个ulp。资产文件的结构、键序与数字版式与Python完全相同（逐token比较，版式差0处），差别只在部分数字的末位，所以没有一个文件逐字节相同，但若数值相同则字节也相同。
- sidecar（κ、s_m0、s_m、孔份额、ρ_tube、ρ_H_eff、净面积比、孔比、结块与颈框各量）：最大绝对差5.3e-14，最大相对差7.4e-14。
- 认证：Swift认证器对Swift生成的资产、以及对Python生成的资产，39个输入的判定都与Python证书逐项相同（全部C1到C10过、C2为正）。绝对值大于1e-6的数值最大相对差6.5e-9（`syn-ellhole25`的C6结块相似偏差，其值6.4e-6本身就是舍入量）；绝对值不超过1e-6的量（孔位置偏差、设计映射偏差这类本应为0的舍入量）最大绝对差8.5e-12。仅有的整数差是23处取极值的下标：C2的`NM.triangle`（无孔输入的max是精确相似，全部三角形的λ_min相同到舍入级，argmin由末位决定）与C8的`designMapDevAt`（偏差本身是1e-14倍a1的舍入量，argmax无意义）；对应的极值本身相同。
- 参照自身：本机新跑的Python生成与已提交的`generated-assets/`逐字节相同，新跑证书与`results/stageA-default.json`逐项相同，说明对照基准就是决策274的归档结果。
- 确定性：Swift批处理跑两遍，全部资产、sidecar与证书逐字节相同。

差异来源（都是舍入级，没有发现放大）：numpy对数组求和用成对求和，Swift按下标顺序累加；边界元线性方程组numpy走LAPACK`gesv`，Swift用自写的部分选主元LU；均值坐标内点numpy用稠密矩阵乘，Swift按稀疏下标累加；2×2特征值、Umeyama用闭式代替LAPACK特征分解与SVD；Gauss-Legendre节点由Newton迭代求得；`log`、`atan2`、`exp`来自Darwin libm而numpy可能用自带的向量化实现。

**边界元单独核对（`results/equivalence-flow.json`）。** 八个有孔生成输入normal孔上的边法向速度检查，Swift与Python的RMS相对差不超过3.5e-12，判定相同：正确实现全过（2.6e-4到4.1e-3），F6（数据以c为中心）与F8（中点配置）全部拒收（F6最小为`syn-ellhole5`的1.19e-2，与Python同）。多孔薄壁算例N4的外环比：逐孔规则0.96777068755986（Python差8e-16），总份额规则1.09781295320362（差6e-16）。R1裸Poisson闭孔时间0.33509966800268176，与Python逐位相同。

## 两处修正

决策274登记、产品移植时实施的两条规则，在Swift默认模式中实施：

1. **多孔时ρ_tube的f取全部孔的总份额**（单孔不变）。认证器C5目标带同步采用总份额（`totalHoleShare`）。
2. **κ按净面积修正后的s_m重算**：第一遍以`κ0=-ln(ρ_H_eff)/s0`积到s0求出s_m，第二遍以`κ=-ln(ρ_H_eff)/s_m`积到s_m。Python的κ是修正前的，孔比实为`ρ_H_eff^(s_m/s0)`。

分开量化（`results/product-rules.json`，与对照模式相比）：

- 规则1单独：全部有孔输入（treble、donut、new-glasses、syn-chole、两个椭圆孔、偏心孔、薄环）的输出与对照模式逐字节相同。原因是现有多孔输入只有new-glasses，其两孔总份额0.196，ρ_tube(0.196)=0.296仍低于ρ_H=0.72。规则1只在N4类多孔薄壁上起作用：裸流外环比由0.9678变为1.0978（上一节）。为在资产层面检验，本目录新做了两个多孔薄壁输入`syn-twowindow`（两孔份额0.388，总0.775）与`syn-twowindow-b`（0.372，总0.744），见`scripts/make_twowindow.py`与`inputs/`；但它们在两种模式下都被面积表拒绝（`area_table`，区域s0，对照模式在第33样本、相对回落0.0052与0.0028，产品模式在第34与45样本），Swift与Python对照模式的失败位置与回落值相同。回落的是被第一个孔划分的扇区s0，与balloonc「只有第一个孔驱动扇区划分」的警告及`syn-twohole`在legacy三帧上的面积表失败同类，不是本规则造成，所以规则1在资产层面只能由裸流算例证明。
- 规则2单独与两条规则合用结果相同（现有输入上规则1无作用）：只改变有孔输入的max关键帧，放气关键帧不变。孔比由`ρ_H_eff^(s_m/s0)`变为`ρ_H_eff`到2e-14以内：treble 0.720012→0.720000、donut 0.720017→0.720000、new-glasses两孔0.720057→0.720000、syn-chole 0.719900→0.720000、两个椭圆孔与偏心孔0.720005左右→0.720000、薄环0.918955→0.918713（目标0.9187130）。max顶点最大位移：薄环0.040mm（外环0.033mm），syn-chole 0.0054mm，new-glasses 0.0018mm，其余不超过0.0004mm。净面积比不变（1.7248444，薄环1.7248377→1.7248386）。外环面积比变化不超过2e-4（薄环1.07606→1.07587）。C1弦最小三角与C2余量的相对变化不超过0.1%（最大为薄环N→M的C1由13.525降到13.520mm²、C2由0.5600降到0.5597，以及syn-chole N→M的C2由0.4729到0.4730）。
- 产品模式（两条合用）下阶段A的39个可生成输入认证全过、C2全为正，31个无孔输入与对照模式逐字节相同；`syn-uarm`仍按设计`neck_flanked`。

## 红控

Python候选的红控R2到R20（`run_stage_a.part_red`，含R16与R18所用的8个基线生成）与阶段C（七个legacy三态、11个局部编辑样本的16次认证、R7三例）原样运行时共发生150次认证与106次生成，全部被记录（`results/equivalence-red.json`按R编号分组）。

- **认证器判定：** Swift认证器对这150个保存下来的资产（连同当时的sidecar、模式、reference与sigma_b）给出的`failed`、`passedAll`与`passedAllWithC2`全部与Python相同。各组：R2 2、R3 1、R4 1、R5 1、R6 10、R8 24、R9 1、R10 1、R11 10、R12 2、R13 5、R14 4、R15 10、R16 8、R17 6、R18 16、R19 2、R20 12、基线8、阶段C legacy与编辑23、R7三例（含弦中段翻转）。绝对值大于1e-6的数值最大相对差1.8e-8；整数差3处，两处是R9、R10线性变换下λ_min全部相等时的argmin下标，一处是R7「孔缩成一点」中C1非正三角计数46对45（孔缩成一点时部分三角形的弦最小值恰为0，符号由舍入决定），判定都不受影响。
- **带故障的重新生成：** 106次生成用Swift按记录的参数与故障（`rho_A`=1.3、横向混合反向、σ_neck=σ_n、第一轮颈框、无汇、ρ_H=1、均匀汇、无ρ_tube、字面切向滑移、root到knot过渡、侧翼规则关闭、去掉平移项、颈身轴向σ_n、F6、F8）重生成并认证。104次的关键帧与Python差不超过1.7e-15m（R14的treble为6.9e-15m），判定相同；R6、R12、R13、R16、R17、R18、R19等由生成器故障驱动的红控都在Swift中复现了原结论。两处不同都在R14（字面Neumann流带切向滑移，红控本身要证明它不可用）：`syn-ellhole5`的max差9.2mm，Swift拒收C1、C3、C5，Python拒收C1、C3、C5、C7、C8；`syn-chole`Swift在面积表处拒绝生成，Python生成后拒收C1、C3、C5、C6、C7、C8。`scripts/slip_sensitivity.py`把Python自己的normal坐标扰动±1e-15m再生成，`syn-ellhole5`的max变化10.3mm、`syn-chole`变化117mm、treble 4.8e-14m：切向滑移使固定孔环顶点聚集，这条路径对末位扰动是混沌的，Swift与Python的差异就是这一敏感性，两边都拒收，结论「字面流不可用」不变。
- **R1与R18：** 见「等价性」中边界元一段，结论与Python相同。

## 性能

`results/timing.json`，单线程，同一台Apple M5（macOS 26.5.1），各自顺序运行。Python阶段A跑于16:06（load average约15到20），Swift阶段A跑于16:33（约17到24），其它轨道同时在跑，只能作量级对比。

| 输入 | 个数 | Python生成s | Swift生成s | 倍数 | Python认证s | Swift认证s | 倍数 |
|---|---|---|---|---|---|---|---|
| 无孔 | 31 | 6.00 | 0.52 | 11.6 | 9.29 | 1.02 | 9.1 |
| 有孔 | 8 | 131.62 | 24.63 | 5.3 | 4.32 | 0.86 | 5.1 |
| 合计 | 39 | 137.61 | 25.15 | 5.5 | 13.62 | 1.88 | 7.3 |

单个输入：round生成0.117对0.021s、认证0.212对0.033s；treble生成12.24对1.86s；donut 11.06对1.68s；new-glasses（两孔96面板）34.7对7.7s；syn-chole 10.6对3.0s；syn-thinring 16.5对2.1s。有孔输入的时间几乎全在每个RK4子步重解的稠密边界元（240步×4子步×2遍=1920次，每次组装16个Gauss点的面板对并做一次LU）。红控整轮Python为1086s（load average 50到67，负载比阶段A高得多），Swift重生成106次150s、认证150次11s，负载不同，不作倍数比较。

## 进balloonc的接口建议

以下是建议，没有实施；是否与何时接入由编排者决定（见返回的待裁决事项）。

1. **位置与依赖。** 生成器与认证器进`Sources/BalloonMeshKit`（与`KeyframeGenerator`、`AreaTableBuilder`同层），只依赖Foundation与BalloonCore的值类型，不进BalloonCore运行时，也不链接Accelerate，保持开发指引3.1的无GUI与可移植边界。data侧的`SSFJSON`只为读写Python口径的资产与sidecar而存在，进balloonc后改用现有`BalloonMeshAsset`的Codable与`Vector2`，本目录的`V2`、`Panel`等换成BalloonCore已有类型即可，数值代码不变。
2. **管线顺序。** 现在`MeshPipeline.build`是「划分 → legacy三帧 → 面积表 → 三角化」。SSF需要normal的内点、三角形与均值坐标权重（结块相似与C1读它们），所以顺序要改为「划分 → 三角化 → SSF三帧（deflated为颈框映射，max为Neumann流）→ `AreaTableBuilder.build` → 认证器」，面积表直接用Swift原版，去掉Python复刻。认证不过即编译失败并报出失败的门与位置，不回退到legacy，也不修补（设计3.5）。`syn-twohole`现在失败在legacy三帧的面积表单调性上，换成SSF后这一步不再经过legacy三帧，是否能过要在接入时实测；但本目录的两个多孔薄壁输入在SSF三帧上也被面积表拒绝（扇区只由第一个孔划分），多孔输入的分区需要单独处理。
3. **API形状。** 建议`SSFTriState.generate(plan: RegionPlan, interior: InteriorMesh, law: LatexLaw) throws -> (Keyframes, SSFReport)`与`SSFCertifier.certify(asset: BalloonMeshAsset, mode: .generator(SSFReport) | .manual, reference: BalloonMeshAsset?) -> SSFCertificate`。`SSFReport`承载本目录sidecar中的量（κ、s_m、ρ_H_eff、颈框u_J、a1等），供认证器C5、C7、C8读取声明值；它写进balloonc的`--report`报告，不进`.balloonmesh`，格式与字段语义不变。
4. **常数。** ρ_A、σ_b、σ_neck由`LatexLaw.calibrated`与资产λ字段导出，ρ_H=0.72（Q55）、σ_n=0.98、β_J=1.3、L_b=1.5×2a1、L_k=h_k、χ窗1.5、RK4 240步、边界元子面板1是全局常数，不读逐形状覆盖；两处产品规则（总孔份额、κ用修正后s_m）是唯一实现，不做开关，本目录的`compat`模式只留在data侧作等价性对照。`GenFaults`与`BEMFaults`只用于红控重放，不进产品代码；balloonc的红控改为单元测试里构造的错误输入。
5. **手动三态。** 认证器的`manual`模式（C1、C3到C6，C5只要求孔面积为正，C6只门控气嘴身份、顺序与轴）可以直接作为用户手动编辑三态的准入检查，与自动生成共用一份代码。
6. **确定性与移植。** 本实现不用线程、字典遍历、fma，求和顺序固定，同机两次运行逐字节相同；`log`、`atan2`、`exp`、`cos`来自平台libm，跨CPU架构或Windows上的逐位一致没有测，不能承诺。若产品要求跨平台逐位一致，需要自带这几个函数的实现，这是单独的工作。
7. **成本。** 有孔输入的成本来自每个RK4子步重解的稠密边界元（48到96个面板、1920次求解），见「性能」。进balloonc后是离线编译成本，不在运行时；若嫌慢，单孔时孔多边形在流中精确保持相似，Galerkin矩阵在相似变换下不变，可只分解一次（会改变舍入级结果，需要重做本等价性门）。

## 限制

1. 等价性只在本机（Apple M5、macOS 26、Swift 6.3.3、Python 3.14.6、numpy 2.5.1）上测，范围是阶段A的40个输入、两个新增薄壁双孔输入、Python红控与阶段C记录下来的全部认证与生成调用；常数扫描的各档与RK4、边界元收敛批处理没有在Swift中重跑。
2. 没有移植`passive_report`（平流内点、sym(DΦ)网格）与作图；它们只上报，不影响任何门。
3. 两处产品修正只在data侧实施与量化，balloonc、`Resources/meshes`与动态都没有接入或重跑；规则2改变了有孔资产的max关键帧（不超过0.04mm），有限阶段B的动态结果是按Python口径资产跑的，没有用产品口径资产重跑。
4. 两个薄壁双孔输入由主checkout中2026-09-20构建的balloonc编译（该构建之后balloonc只有无装饰分支与注释的改动，本输入带结口装饰），只用来检验规则1，不代表它们是合理的气球形状；它们的放气与动态没有目检。
5. 计时在其它轨道并发运行、负载很高的机器上测得，只能作量级对比，不能当产品编译时间。
6. 跨CPU架构与Windows上的逐位一致未测。

