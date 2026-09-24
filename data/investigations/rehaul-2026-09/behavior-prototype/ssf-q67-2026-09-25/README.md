# SSF-Q67批：max颈部项、极限拉伸分数0.995、认证C8/C11/C12与LF0c、不含颈部项的腔压面积表

任务标识`SSF-Q67-2026-09-25`，2026-09-25，Claude Opus 5.5，worktree分支`claude/v2-ssf-q67-2026-09-25`（基点main`594e4c8`，含P3-A、P3-C1、P3-D1集成，不含边界阻力）。依据：需求方裁决Q57下的2026-09-25裁决注（σ_neck=λ_std^(-1/2)，放气态关键帧即颈部球皮的静止参考）、Q67、Q68（`docs/requirements-open-questions.md`末几条）；单腔局部充盈设计`docs/handoff/v2-single-cavity-local-fill-design-2026-09-24.md`第2.13节、第6节、第8节门LF0b与LF0c及红控、第9节SSF-Q67批；SSF设计`docs/handoff/v2-tri-state-reference-ssf-design-2026-09-23.md`末尾增补；静态核对`neck-max-reference-2026-09-24/`（按0.985）。没有改`Kernel.swift`与`World.swift`；所有动力学在`$TMPDIR`的源码副本上编译与运行。

## 结论摘要

- **极限拉伸分数暂定0.995**（Q68的目标值，与1.x round相同），λ_ref=0.995·λ_max=5.77669，ρ_A=1.760044，S_B=1.326667。依据只有P3-D1均匀充盈上的第5节极限数值检查：六个可登记形状（round、notes、bunny、heart、treble、rabbit-cookie）从标准以1.x默认0.5 s与10 s的toMax充到极限并在极限静置，名义预算8与上限32原型两臂都是0交叉、0反向、0段失败、0拆分，没有一个段用满8次outer（单岛最多6次），这部分不受分数影响；deflated到极限再到空的cycle中，基线臂的未收敛提交与seed失败全部出现在低充盈段（f<0.5的充气起步与放气末段，round另有一次f=0.50的放气段），上限32原型下0未收敛提交、run全部完成，但放气阶段（toEmpty）的Newton负担随分数增加：基线臂未收敛提交六形状合计134对0.985的124，round用满8次的段33对21（第5节）。0.995满足本批判据，所以没有逐档试0.990与0.9925；Q68点名的LF16、LF17与局部充盈分配层（LF9b凸性、LF3、Λ二分）在f接近1处吃硬化曲线，本批没有检验，0.995须在P3-D2a、P3-D2b按这些门重核，失败时按Q68退到0.990、0.9925逐档试（第8节未决2）。
- **七个资产**（`assets/`，Swift移植产品模式生成）经Swift认证器（产品规则）与独立的Python认证器全过C1到C12，C2为正。0.995下rabbit-cookie、donut的颈部边与treble的主体边相对放气态略超λ_max（最多+4.2%），各形状颈圈过渡带有三角超λ_max 1.2%到4.0%，C12只报告（第2节第三张表，第8节未决9）。Python候选与Swift移植在对照模式下对阶段A的40个输入逐项一致（关键帧、`maxNeckDisplacement`、`unstretchedEdgeLength`最大差1.6e-15 m，证书判定全同）。
- **n_max/n_std**（P3-D1声明腔响应，腔压取不含颈部项的面积表）：round 5.27、notes 6.73、bunny 5.55、heart 5.41、treble 6.27、rabbit-cookie 5.60；1.x依次4.88、3.48、3.12、3.14、3.41、3.16。去掉颈部项同分数时round为4.877，与1.x的4.877相同（1.x round本就是0.995）。1.x其余形状用0.985，所以统一0.995后非round形状的极限气量是1.x的1.7到1.9倍（见第8节未决1）。
- **颈部**：269口径上颈e_L为+0.65到+0.98，50%站e_W为+0.75到+1.11，颈根e_W不超过+0.06，round上颈38.4 mm到99.7 mm（等比放大51.0 mm），与0.985时的静态核对同量级（颈身鼓起σ_neck·λ_std-1=+108.7%与分数无关）。
- **红控**R-LF13至R-LF13g、R-LF14b至R-LF14d在七形状上全部变红（Python与Swift认证器都红）；审查后新增的R-S1a、R-S1b（不带sidecar认证故障资产）与R-S4（M_SSF主体行保面积各向异性拉伸）也变红（第3节、第9节）。
- **GS门**：WorldTests 101/101通过，与集成分支`green-dh.log`逐行相同，只多出两行`GS6-Q67`与`GS7-Q67`（新资产的重锚）。P3-M气体单元门37/37通过。

## 1 改动

### 1.1 生成器（Python候选与Swift移植同改）

`candidate-tri-state-reference-ssf-2026-09-23/scripts/ssf_generator.py`、`ssf-swift-port-2026-09-24/swift/SSFGenerator.swift`：

- 新参数`lambda_fraction`（默认`LAMBDA_FRACTION=0.995`）：ρ_A=(分数·λ_max/λ_std)²，λ_ref=分数·λ_max，S_B=sqrt(ρ_A)。模块常数`RHO_A`仍保留（旧红控对它打补丁）。
- 新参数`neck_max`（默认开）：在同一颈框里构造`F_M=NeckFrameMap(σ_b→S_B, σ_neck→λ_ref·σ_neck, σ_n→S_B)`，颈部位移`Δ=F_M(N)-A_body(N)`，`A_body(x)=O+(S_B·u+C)·a+S_B·w·p`，`C=h_M(u_b)-S_B·u_b`，`u_b=u_J-L_b`；`u≤u_b`的主体行上Δ置为精确的0。`keyframes.max`写`M_SSF+Δ`，新增资产字段`maxNeckDisplacement`（每个边界顶点的Δ，`{x,y}`），加入后资产键按字母序排列（与balloonc一致）。σ_neck按Q57裁决取λ_std^(-1/2)，仍是参数。
- 新参数`rest_edges`（默认`deflated`）：`unstretchedEdgeLength[i]=|D[next(i)]-D[i]|`，两端都是气嘴六点的结块边（5条：颈根到结口、结口到唇、唇到唇）保留编译值。`normal`保留编译值。
- sidecar新增`lambdaFraction`、`lambdaRef`、`S_B`、`netRatioMaxSSF`、`neckMax`（S_B、λ_ref、颈身max系数、主体行常数C、非零顶点数、最大位移、结块平移）、`restEdges`（规则、保留的边、与编译值之比的范围）。
- `lambda_fraction=0.985, neck_max=False, rest_edges='normal'`逐字节重现决策274第二轮的资产（Python对`generated-assets/`逐字节相同；Swift对照模式与之差不超过6e-16 m，与移植原有的舍入差同级）。
- Python另有只供红控的故障参数（不进DEFAULTS）：`fault_neck_sigma_max`、`fault_knot_sigma_max`、`fault_neck_ramp_Lk`、`fault_area_rescale`。
- Swift命令行`ssf certify`新增`--lambda-fraction`、`--no-neck-max`，`batch`与`certcases`接受`lambdaFraction`、`neckMax`。

### 1.2 认证器（Python与Swift同改；Swift的C11、C12在新文件`SSFNeckChecks.swift`，仍不依赖生成器）

- `M_SSF=max-maxNeckDisplacement`（字段缺失时为0）：C5的max孔项与位置、C7孔律、C8面积项、C6结块相似的主体比例与作者贡献表的269归一读`M_SSF`；C1、C3、C4、C6结块点对与C10读实际max。
- 设计常数不从sidecar读：分数（认证器常数0.995，可由调用方指定）、ρ_A、σ_n=0.98、σ_neck=λ_std^(-1/2)、颈框β_J=1.3、Lb_factor=1.5、Lk_factor=1.0。C7、C8与C9的颈交界改用设计默认β_J；`frameConstantsAtDesignDefault`（sidecar声明的这六个值与设计相同）进C8与C11的passed。
- C11：认证器用C8的闭式`design_deflated`换max参数（σ_b→S_B、σ_neck→λ_ref·σ_neck、σ_n→S_B）减去主体行相似，独立重推Δ，与资产字段逐顶点之差不超过1e-3·a1。
- C12（门LF0b）：相对放气态的三角面积拉伸（均值坐标内点，按normal质心在认证器自己的颈框里分类）按类与λ_ref之差：主体0.03、耳朵与杆0.03（非气嘴喉道多边形内的三角；notes的杆无喉道，并入主体）、颈圈过渡带0.05、颈身0.10；结块四点max/normal等于S_B（1e-3），按不含颈部项的面积表269归一后为1（5e-3），结块三角逐个不超过1.40·分数/0.985（=1.4142，见下），扎紧段斜坡介于结块与颈身之间；N→max弦上三角最小面积比不低于0.5；269上颈root、25%、50%、75%、shoulder五站宽度在max上单调不减；颈根宽度增长不超过50%站增长的2倍；颈部顶点（颈集与u>u_J-L_b且|w|≤a2的外环顶点，去掉结块四点）转角增加不超过30°、绝对值不超过110°；knot起12条外环边的chainJump不超过`M_SSF`的2.5倍；颈框行外主体顶点的主体口径269尺度与`M_SSF`之差不超过1e-3；可见性下限269口径e_L与50%站e_W不低于+0.07。只报告：neck_main口径e_L与各站e_W、孔环边拉伸、净面积/`M_SSF`。
- 审查修订（第9节）：生成器模式下C11、C12只要设计含颈部项（默认）或资产带`maxNeckDisplacement`就必须运行，不再依赖sidecar；缺sidecar时C7、C8记为失败（`sidecarMissing`），`frameConstantsAtDesignDefault`为假，C11随之失败，所以`passedAll`为假（S1）。C12的主体项改为对认证器自己能导出的目标：无孔形状要求主体口径269尺度与1之差不超过1e-3，且颈框行外主体顶点对normal的相似拟合残差不超过1e-3·a1（源项流在无孔形状的主体上是纯相似，实测残差不超过1e-13·a1）；有孔形状（treble、donut）的源项流主体本身不相似（269尺度0.998与0.981，残差0.13与0.05·a1），认证器没有闭式，只报告（`body269Gated`为假）；原来的`body269DevFromSSF`在C11成立时恒为0，保留为只报告（S4）。C12新增只报告的`overLambdaMax`：外环与孔环逐边、逐三角相对放气态的拉伸对λ_max，列出超λ_max的边（起点、拉伸、是否在Δ非零处）与各类超λ_max的三角数（S5）。
- 结块三角上限的换算：设计的1.40是按0.985的七资产静态实测（结块拉伸S_B/σ_n=1.340，逐三角最大1.392，treble）留的余量；结块随S_B相似，分数改为0.995后结块基值升到1.354，treble逐三角最大为1.406，按Q68「按0.985算的容差按新分数重算」把上限乘以分数/0.985。其余容差是相对λ_ref或相对等比基线的量，不随分数变。

### 1.3 声明腔响应与P3-D1登记

- `P3GasMediumMath.swift`：`P3ChamberResponse`新增`stretchArea`（Ã(f)，未给出时等于`chamberArea`，对旧资产逐位不变）与按fill的接口`lambda(fill:)`、`membranePressure(fill:)`、`membranePressureFillDerivative(fill:)`；`equilibriumMoles`、`P3FillMap`的平衡压力、状态导数、势的分部积分与`molesDerivative`的压力项都改为在Ã上取λ、周长l0·λ与Laplace分母，体积与面积行照旧取实际面积；`kinkFills`在Ã上求。
- `WorldGas.swift`（任务清单外的必要改动）：`GasMeshFile`可选解码`maxNeckDisplacement`，有该字段时以`(D, N, max-Δ)`上的腔多边形面积表作`stretchArea`。不改它，P3-D1的登记读不到Ã，新资产会落入R-LF14b（λ(1)=5.89到6.00，越过硬化截断）。
- `WorldTests.swift`：`Paths.q67Assets`与`Paths.q67LambdaFraction`；`gasFixture`与`loadAsset`可指定资产目录；GS6与GS7各自在legacy资产上照旧运行（输出行逐字不变），再在新资产上跑一遍，打印`GS6-Q67`与`GS7-Q67`。GS6-Q67另判Ã在f≤0.5与腔面积逐位相同、f>0.5小于腔面积、λ(1)与分数·λ_max之差不超过5e-4且低于截断、(0.5,1)内无折点；GS7-Q67另报n_max/n_std。
- `phase3-math-2026-09-23/gas/red-RG7.diff`（任务清单外）：RG7改的正是`equilibriumMoles`那一行，按新行重锚为同一故障（不扣液体体积）；重跑仍在GS6b、GS6d、GS6e、GM3变红（`results/p3m-gas-red-RG7.log`）。其余触及`P3GasMediumMath.swift`、`WorldGas.swift`、`WorldTests.swift`的红控diff（P3-M、P3-D1、集成三组）对改动后的文件干跑都能打上。

### 1.4 AssetAdapter

`probe/AssetAdapter.swift`用`unstretchedEdgeLength`的两处：

1. `ProbeAsset.masses`（365到380行起）：2.8 g按相邻两条外环边的静止长度分到边界顶点。新资产颈部静止长度变长，颈部行的质量份额由legacy的0.11到0.20升到0.13到0.23（round 0.148→0.226），气嘴六点的份额由0.076到0.107变为0.083到0.107（相邻颈部边变长）。读它的有`makeState`（旧的只有边界的probe路径），以及若干probe运行器里以它加权的动力学诊断：`candidate-tri-state-reference-ssf-2026-09-23/dynamic/TriStateCycleMain.swift`、`world-contact-2026-09-23/wall-push/WallPushMain.swift`与`two-ball/TwoBallMain.swift`、`world-contact-phase2-2026-09-23/window-push/WindowPushMain.swift`、`candidate-pressure-neck-2026-09-23/PressureNeckMain.swift`、`candidate-coupled-material-step/`下几个运行器的`rigidRemovedRMS`与`residualSpeedRMS`。这些诊断在SSF-Q67资产上会随颈部质量份额变化而偏移，与legacy或决策274第二轮资产上的读数不可直接比较（审查S6）。2.x World核的构造只用`materialMasses`（normal三角面积份额）与结口行，新旧资产逐位相同，所以WorldTests与P3-D1的动态不受影响。
2. `makeReferenceShape`外环距离约束的静止长度（137到150行起，Kernel中为只受拉的边长行）：新资产上颈身边在max的拉伸为4.9到6.1（多数恰为λ_ref=5.777），若沿用编译值则为4.6到12.3，会把颈部拉回。2.x World的构造（`makeSharedInflationReference`经法向松弛把环边静止长度换成normal边长，WorldTests的`assetKernel`与P3-D1运行器又只保留结口行）不读这一字段，结口行静止长度（放气态结口距离）新旧逐位相同。

本批在`AssetAdapter`中加了两项：可选解码`maxNeckDisplacement`并在`ProbeAsset.maxNeckDisplacement`中给出；有该字段的资产，结块边以外每条边的`unstretchedEdgeLength`必须等于放气态边长（1e-12相对），否则拒绝加载。核对输出`results/adapter-check.txt`（`adapter/run-adapter-check.sh`）。

## 2 七资产

`assets/<shape>.balloonmesh`、`.ssf.json`（sidecar）、`.cert.json`（Swift认证器，产品规则）、`.pycert.json`（Python认证器）；`scripts/make_assets.py`生成，同机重跑逐字节相同。表出自`results/assets-table.md`（`scripts/table.py`），n_max/n_std与ΔP_max出自`results/lf0c.json`（donut有六个环段腔，P3-D1登记拒收，不适用）。

|形状|认证Swift/Python|n_max/n_std（无颈部项/1.x）|ΔP_max kPa|269上颈长N→max mm（等比）|e_L|e_W 50%站|e_W 75%站|颈根e_W|neck_main e_L|
|---|---|---|---|---|---|---|---|---|---|
|round|过/过|5.27（4.88/4.88）|111.8|38.4→99.7（51.0）|+0.956|+1.087|+1.087|+0.006|+0.881|
|notes|过/过|6.73（6.11/3.48）|171.6|13.5→31.6（17.9）|+0.773|+0.822|+1.049|+0.027|+0.641|
|bunny|过/过|5.55（4.93/3.12）|114.3|31.5→82.0（41.9）|+0.959|+1.075|+1.087|+0.045|+0.797|
|heart|过/过|5.41（5.01/3.14）|118.0|27.8→70.4（36.8）|+0.910|+0.974|+1.087|+0.006|+0.863|
|treble|过/过|6.27（5.90/3.41）|161.1|14.9→36.6（19.8）|+0.858|+0.745|+0.931|+0.057|+0.701|
|rabbit-cookie|过/过|5.60（5.09/3.16）|121.8|10.5→23.1（14.0）|+0.651|+0.754|+0.901|+0.007|+0.774|
|donut|过/过|不适用|不适用|30.0→76.9（40.4）|+0.975|+1.111|+1.110|+0.008|+0.869|

各区域相对放气态的三角面积拉伸与λ_ref之差（面积加权），及C12的其余读数：

|形状|主体|耳朵与杆|颈圈过渡带|颈身|扎紧段斜坡|结块三角最大（上限）|转角增加/绝对值°|chainJump（对等比）|上颈相邻站宽比|颈根增长/50%站增长|净面积/M_SSF|C8面积差|C11差/a1|
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
|round|-0.0002|无|+0.0050|-0.0102|-0.5630|1.360（1.4142）|23.5/50.3|3.77（1.99倍）|1.68、1.52、1.26、1.28|0.19|1.0517|4.4e-16|1.0e-14|
|notes|-0.0005|无|+0.0132|+0.0000|-0.4063|1.379（1.4142）|20.0/80.8|3.15（1.91倍）|1.81、1.45、1.31、1.18|0.26|1.0642|3.3e-16|9.5e-15|
|bunny|-0.0006|-0.0002|+0.0137|-0.0482|-0.5784|1.396（1.4142）|14.2/53.3|3.44（1.98倍）|1.99、1.47、1.17、1.16|0.22|1.0583|6.7e-16|1.0e-14|
|heart|-0.0003|无|+0.0067|-0.0077|-0.4917|1.360（1.4142）|27.3/71.7|3.27（1.69倍）|1.74、1.53、1.31、1.19|0.21|1.0518|1.1e-16|9.4e-15|
|treble|-0.0006|无|+0.0254|-0.0571|-0.5633|1.406（1.4142）|11.8/67.4|3.66（2.00倍）|1.72、1.42、1.30、1.23|0.31|1.0407|5.2e-10|1.4e-14|
|rabbit-cookie|-0.0007|-0.0001|+0.0223|-0.0833|-0.5776|1.361（1.4142）|23.4/105.3|2.24（1.26倍）|1.79、1.44、1.27、1.20|0.25|1.0521|3.3e-16|5.2e-15|
|donut|-0.0011|无|+0.0141|-0.0303|-0.5841|1.364（1.4142）|28.7/54.5|3.71（1.90倍）|1.55、1.58、1.24、1.37|0.18|1.0641|1.1e-09|4.7e-15|

主体项与相对λ_max的拉伸（C12，审查S4、S5；λ_max=5.8057，λ_ref=0.995·λ_max，出自`results/assets-table.md`第三张表）：

|形状|主体269尺度-1|主体相似残差/a1|主体项作门|边最大/λ_max|超λ_max的边（起点、拉伸，Δ为颈部项非零处）|三角最大/λ_max|超λ_max的三角（按类）|0.985下超λ_max的边/三角|
|---|---|---|---|---|---|---|---|---|
|round|1.1e-15|7.2e-14|是|0.9950|无|1.0132|过渡带6|无/过渡带1|
|notes|6.7e-16|7.1e-14|是|0.9950|无|1.0122|主体1、过渡带5|无/过渡带1|
|bunny|0|7.0e-14|是|0.9950|无|1.0389|主体3、过渡带6|无/过渡带4|
|heart|6.7e-16|9.3e-14|是|0.9950|无|1.0130|主体1、过渡带4|无/过渡带2|
|treble|2.3e-3|0.13|否（有孔）|1.0056|e25到e27、e53、e54：5.807到5.838（主体，Δ为0）|1.1354|主体62、过渡带6|无/主体25、过渡带5|
|rabbit-cookie|0|6.2e-14|是|1.0423|e3 5.981、e91 6.051（颈身，Δ）|1.0219|主体3、过渡带5|e3、e91（最大5.990）/主体1、过渡带4|
|donut|1.9e-2|0.051|否（有孔）|1.0023|e4 5.816、e89 5.806、e90 5.819（颈部，Δ）|1.0399|主体290、过渡带16|无/主体117、过渡带7|

读法：外环边大多恰为λ_ref（边最大/λ_max=0.995）；超λ_max的边有两类，一类是颈部项的逐边不均（rabbit-cookie颈身两条边、donut颈部三条边），一类是有孔形状的源项流（treble孔附近的主体边，Δ为0）；逐三角的超出集中在颈圈过渡带（七形状最大5.876到6.037，超λ_max 1.2%到4.0%）与有孔形状孔周的主体三角（treble最大6.592，+13.5%）。0.985下rabbit-cookie的两条颈身边已经超λ_max（最大5.990），其余形状的边不超，三角的超出也少得多，所以0.995把原有的逐边、逐三角不均推过了λ_max。C12对这些只报告，不改分类门（分类门按面积加权值）；LF17「颈部边λ不超过λ_max」对参考几何本身已超的形状是否放宽待定（第8节未决9）。

扎紧段斜坡按设计只要求介于结块（约1.35）与颈身（约5.7）之间，与λ_ref之差不作门。C1的N→max弦最小面积比七形状都是1.000（弦上没有三角小于normal），D→N弦为0.031到0.044（放气态本身的压缩）。孔环（treble与donut）边拉伸在max为3.695（0.640·λ_ref），与SSF原max相同，只报告。

## 3 门与红控读数

- **对照门**（`results/equivalence-q67.json`，`scripts/equivalence.py`）：沿用Swift移植的门（`port_checks.GATE`），扩展到新字段。阶段A的40个输入（七资产、5个新SVG、7个合成输入、21档颈长），Python生成与认证对Swift对照模式生成加`compat`规则认证、以及Swift认证器对Python资产：`gatePassed`为真；关键帧最大差1.55e-15 m、`maxNeckDisplacement`4.4e-16 m、`unstretchedEdgeLength`2.2e-16 m，sidecar相对差7.2e-14，证书大数相对差4.9e-9、小数绝对差5.8e-12，判定全同。七资产以外有4个输入C12不过（两边判定相同）：syn-chole（结块三角1.42、C1弦比0.47）、syn-thinring（结块三角1.48、C1有一个三角翻转）、necksweep-L14.00（chainJump为等比的2.53倍）、necksweep-L16.50（C1弦比0.45）；syn-uarm仍按设计以`neck_flanked`拒绝生成。
- **LF0c**（`results/lf0c.json`，`lf0c/run-lf0c.sh`）：六个可登记形状λ(1)=sqrt(Ã(1)/A_defl)与0.995·λ_max之差不超过6.2e-8（treble），低于截断5.8029，[0.5,1]内无折点；ΔP_max与同一资产去掉颈部项（max=M_SSF、无字段）逐位相同；65个fill上`volume(fill:)`按腔面积、`membranePressure(fill:)`按Ã逐位成立。donut不适用（登记拒收），六个环段在Ã上的λ_k(1)为5.763到5.791（源项流环段本身不相似，最大相对差2.4e-3），实际面积上含颈部的s0段为6.855，P3-D2接入环段时必须同样取Ã。
- **静态红控**（`results/red-controls.json`，`scripts/red_controls.py`，Python生成的故障资产，Python与Swift认证器各认证一次，七形状都红）：

|红控|故障|必须变红|变红的检查与读数（七形状范围）|
|---|---|---|---|
|R-LF13|max保持等比放大（无颈部项）|C11、C12|C12颈身类-0.547到-0.521、过渡带-0.297到-0.219，e_L与e_W约0（可见性红）；C11无字段|
|R-LF13b|颈身上限0.8·λ_ref|C11、C12|颈身类-0.261到-0.200|
|R-LF13c|修订稿+20%鼓起形|C11、C12|颈身类-0.462到-0.425|
|R-LF13d|结块也拉到λ_ref|C11、C12|结块max/normal 5.661（C12结块项与C6结块相似都红）|
|R-LF13e|max的扎紧段斜坡改为0.05·L_k，sidecar仍写1|C11|C11差0.60到0.86·a1；C12的结块三角上限也红（1.60到1.76，斜坡变陡拉长了结块三角）|
|R-LF13f|Lk_factor=0.05并如实写入sidecar|C8、C11|C8与C11的`frameConstantsAtDesignDefault`为假；C12亦红|
|R-LF13g|静止参考取`unstretchedEdgeLength`（σ_neck=σ_b）|C12|可见性下限红（e_L、e_W约0）；C8的σ_neck声明亦红|
|R-LF14d|按整腔面积把Q67 max对齐到ρ_A|C8|`M_SSF`净面积比偏离ρ_A为4.0%到6.2%；C12结块与分类亦红|
|R-S1a（审查S1）|max与`maxNeckDisplacement`的颈部项同乘0.5，不带sidecar认证|C7、C8、C11，且passedAll为假|C7、C8为`sidecarMissing`，C11（差0.5·Δ）与C12红；修改前的认证器对这批资产passedAll为真|
|R-S1b（审查S1）|R-LF13资产（无颈部项、无字段），不带sidecar认证|C7、C8、C11、C12，且passedAll为假|C11无字段，C12可见性红；修改前passedAll为真|
|R-S4（审查S4）|`M_SSF`颈框行外主体顶点绕其形心沿气嘴轴拉伸1%，横向因子按割线法解到净面积逐位不变，Δ不变，带sidecar|C12（`body269OK`为假），只要求无孔五形状|五形状只有C12红：相似残差0.19到0.27·a1，269尺度-1为6.3e-4到3.3e-3（notes只靠残差项抓到）；修改前五形状passedAll为真。treble、donut的主体项只报告，只有C5（孔位）红，不作要求|

  Swift产品规则下有孔形状（treble、donut）另有C5失败，因为故障资产由Python（未实施移植规则2）生成，孔比与ρ_H_eff差1e-5级，属预期。
- **R-LF14b与R-LF14c**（LF0c工具内）：腔压按整腔`sqrt(A/A_defl)`取λ时λ(1)为5.89到6.00、[0.5,1]内出现截断折点、ΔP_max 1.15到1.77 MPa、n_max/n_std 31到46，LF0c红；按颈部掩码外三角取主体λ(1)为5.798到5.870（相对差3.6e-3到1.6e-2，notes、bunny、treble、rabbit-cookie越过截断），LF0c红。
- **GS门**（`results/worldtests-green.log`）：WorldTests 101/101；与`phase3-integration-acd-2026-09-24/math/green-dh.log`相比，只在GS6与GS7两行之后各多一行，其余205行逐字相同（Accelerate单线程，`SWIFT_DETERMINISTIC_HASHING=1`）。GS6-Q67：常数对1.x oracle相对差0（登记常数只读标准态），Φ(N(f))=f到1.1e-16，胞目标曲线对Kernel面积目标4.95e-15，Ã低段逐位、高段至少低于腔面积0.53%，λ(1)相对差6.1e-8，donut拒收。GS7-Q67：n_std、1.x定义的极限气量与质量对oracle与质量文件都不变；n_max/n_max1x round 1.081、heart 1.725、notes 1.934、treble 1.838、bunny 1.781、rabbit-cookie 1.771；toStandard、半大气压与存档往返同legacy。
- **P3-M气体单元门**（`results/p3m-gas-green.log`）：37/37，与`phase3-math-2026-09-23/gas/green.log`只差E6c一个舍入量（静压力矩2.425e-15对2.416e-15），同一构建换回原`P3GasMediumMath.swift`时为2.425e-15，E6c不调用腔响应，差别来自同文件的代码生成。该目录原脚本按文件增量编译，基点上已缺`PortableSparseCholesky.swift`无法构建，本批按整模块编译运行。

## 4 与1.x的差异

- 极限气量：1.x只有round的`maxLambdaFraction`为0.995，其余为0.985；2.x七形状统一0.995（Q68），又加Q67颈部体积，所以n_max/n_std round 5.27对4.88（+8%，其中颈部项+8.1%，去掉颈部项时逐位等于1.x），其余形状5.41到6.73对3.12到3.48（1.7到1.9倍）。ΔP_max round 111.8 kPa（1.x实测约112 kPa），notes 171.6 kPa、treble 161.1 kPa（Laplace分母小的形状更高）。
- max颈部：1.x（legacy资产的静态几何，`neck-max-reference-2026-09-24/results/current.txt`）max只在颈根宽17%到26%（rabbit-cookie为-15%，donut +7.5%），269口径上颈e_L为-0.03到0；2.x颈根几乎不变宽（+0.6%到+5.7%），颈身鼓成收向结口的长锥，上颈长为等比放大的1.6到2.0倍。
- 放气态、标准态与颈部静止参考：放气态关键帧与决策274第二轮相同；`unstretchedEdgeLength`由N/λ_std改为放气态边长，颈身边长约为原值的2.09倍。

## 5 极限数值检查（Q68）

在`$TMPDIR/ssf-q67-dyn/`的源码副本上编译（`dynamics/build.sh`）：`base`为工作区源码原样，`nb`为`newton-budget-2026-09-24/arms/nb.py`改写的`World.swift`（`nb-arm.diff`的普查与策略）。`nb`臂不设策略时与`base`逐位相同（round toMax的逐帧记录除CPU时间外全同），带普查；`NB_POLICY=extend NB_CAP=32`即设计文档推荐的上限32原型。运行器`dynamics/LimitMain.swift`沿用P3-D1`GasDynamicsMain`的构造（271面约束、只留结口行、1.x标准态惯性质量、空气阻力、τ=0.04、无重力、1.x默认气体设置），帧长1/120 s、每帧2子步，Accelerate单线程。三种方式：`tomax`（标准态n_std、已打结，第0帧toMax，1.x默认0.5 s过渡，共3.5 s，关掉过充回收使气量停在n_max，即极限静置3 s）；`tomax10`（同上，过渡10 s，共13 s）；`cycle`（P3-D1协议：放气态起toStandard、第180帧toMax、第360帧toEmpty，541帧，默认设置）。汇总`results/limit-summary.md`与`results/limit-f995.json`（`dynamics/summarize.py`、`phases.py`）。

分数0.995（本目录资产）：

|方式|形状|两臂结果|用满8次的段|未收敛提交（基线/上限32）|段失败（基线/上限32）|单岛最多outer|
|---|---|---|---|---|---|---|
|tomax|六形状|全部完成，0交叉、0反向，fill到1，ΔP_max 111.8到171.6 kPa|0|0/0|0/0|4到6|
|tomax10|六形状|同上|0|0/0|0/0|2到3|
|cycle|round|完成，0交叉、0反向|51/61|36/0|0/11（用尽32后拆分）|8/32|
|cycle|notes|完成|36/41|32/0|1 seed/22（21用尽、1 seed）|8/32|
|cycle|bunny|完成|41/48|33/0|3 seed/13（用尽）|8/32|
|cycle|heart|完成|35/43|28/0|0/9（用尽）|8/32|
|cycle|treble|完成|34/44|29/0|0/19（17用尽、2 seed）|8/32|
|cycle|rabbit-cookie|完成|24/29|21/0|0/5（用尽）|8/32|

读法：

- 充到极限与极限静置（tomax、tomax10）在两臂上没有任何Newton事件：没有段用满名义预算，没有seed或接受检查失败，没有拆分。0.995处硬化因子约25（0.985时约8.7）只进入气体映射（n与f的换算、腔压），Kernel看到的是三态参考插值与面积行目标，限位后面积目标为常数，静置时每段1到2次outer即收敛。
- cycle中的事件按阶段与fill分段（`phases.py`）：基线的未收敛提交与seed失败全部在toStandard（放气态起步，f<0.5）与toEmpty（f<0.5）阶段，toMax阶段与f≥0.95的段为0；唯一的例外是round放气段f=0.50的一次未收敛提交（末次q=1.17，上限32下第9次收敛）。同一生成器按0.985出的资产（放气态关键帧逐位相同）toStandard阶段的计数与0.995逐项相同（round 13、notes 5、bunny 11、heart 8、treble 6、rabbit-cookie 2，seed失败notes 1、bunny 3），但这只因为toStandard不超过f=0.5，两种资产的放气态与标准态关键帧逐位相同，不含分数的信息。对分数敏感的是toEmpty阶段（从n_max放气，0.995的n_max更大，cycle中ΔP_max约为0.985的3倍，round 110.4对37.7 kPa，同样的斜坡时长里放掉的气更多）：基线臂toEmpty的未收敛提交0.995对0.985为round 23对20、notes 27对24、bunny 22对20、heart 20对19、treble 23对22、rabbit-cookie 19对19（合计134对124，约+8%）；用满8次的段round 33对21（其中4段在0.5≤f<0.95，0.985为0，另有f=0.50的1次未收敛提交），其余形状29对26、25对22、22对20、26对24、21对20；上限32臂toEmpty用尽32次后拆分合计62对55，notes 13对8、treble 14对11、rabbit-cookie 5对3增加，round 11对12、bunny 10对11、heart 9对10反而略少。legacy资产（round为0.995、其余0.985）的toEmpty未收敛提交为19到26（合计131）、seed失败0到1。所以：充到极限与极限静置不受分数影响；放气阶段有随分数增加的Newton负担，它仍没有造成run失败，上限32下全部由拆分消化；f<0.5的事件本身属于放气态参考与快速斜坡的已知问题（Newton预算设计文档第1节的普查同类），0.995使它在放气阶段略多。换成更严格的动态门（例如LF16每段不超过8次outer）时，toEmpty的这些增量要算在0.995头上。
- 上限32原型下所有run的未收敛提交为0；用尽32次的段按设计失败并拆分，全部在f<0.5的段，拆分后都提交，run全部完成。legacy与0.985资产在同一原型下也有同类拆分（4到21与3到17个）。
- 判据「0交叉、0反向、0失败，上限32下无未收敛提交」：充到极限与极限静置完全满足；cycle满足0交叉、0反向、run 0失败与上限32下0未收敛提交，但在低充盈段有由拆分消化的段失败，其中toEmpty阶段的数目随分数略增（上一条）。据此在P3-D1上暂定0.995，这两档0.990、0.9925未实测。
- 这组检查的覆盖面有限：0.995处硬化因子约25（0.985时约8.7）只进入气体映射，Kernel看到的是三态插值与面积行目标，所以toMax的0事件不能说明分数在硬化奇异处稳定。真正吃硬化曲线的是局部充盈分配层（各区域浴缸曲线的Λ二分、μ_k凸界与LF9b凸性自检、LF3的1e-12约束）与Q68点名的LF16、LF17，都在P3-D2a、P3-D2b，本批没有检验。0.995因此是按P3-D1的暂定值，见第8节未决2。

## 6 复现

在worktree根目录（Python 3与numpy，Swift 6；除`make_assets.py`写`assets/`、各脚本写`results/`外只写`$TMPDIR`）：

```
D=data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25
export VECLIB_MAXIMUM_THREADS=1
python3 $D/scripts/make_assets.py                                   # 七资产与两种认证，约30 s
T=$TMPDIR/ssfq67/eq; python3 $D/scripts/equivalence.py py $T         # 阶段A的Python参照，约75 s
python3 $D/scripts/equivalence.py jobs $T; S=$(bash $D/../ssf-swift-port-2026-09-24/scripts/build.sh | tail -1)
(cd $T && $S batch jobs-q67-compat.json sw/q67-compat > /dev/null && $S certcases cases-q67-pyassets.json sw/q67-pycert)
python3 $D/scripts/equivalence.py compare $T                        # results/equivalence-q67.json
python3 $D/scripts/red_controls.py $TMPDIR/ssfq67/red               # 静态红控，约140 s
bash $D/lf0c/run-lf0c.sh                                            # LF0c与R-LF14b、R-LF14c
bash $D/adapter/run-adapter-check.sh > $D/results/adapter-check.txt
python3 $D/scripts/table.py
bash $D/dynamics/build.sh nb && bash $D/dynamics/run-set.sh f995    # 极限矩阵，约3.2分钟
for s in round notes bunny heart treble rabbit-cookie; do for set in legacy:Resources/meshes f985:$TMPDIR/ssf-q67-dyn/assets-f985; do
  bash $D/dynamics/run.sh nb ${set%%:*}-base $s cycle ${set#*:}; NB_POLICY=extend NB_CAP=32 bash $D/dynamics/run.sh nb ${set%%:*}-extend32 $s cycle ${set#*:}; done; done
                                                                    # 对照集（先python3 $D/scripts/make_assets.py --fraction 0.985 --out $TMPDIR/ssf-q67-dyn/assets-f985）
python3 $D/dynamics/summarize.py f995 legacy f985; python3 $D/dynamics/phases.py f995-base f995-extend32 f985-base legacy-base
```

WorldTests按`phase3-p3d1-gas-2026-09-24/math/run-math.sh`的构建（源码用绝对路径，`#filePath`定位夹具），`VECLIB_MAXIMUM_THREADS=1 SWIFT_DETERMINISTIC_HASHING=1 BALLOON_SPARSE_BACKEND=accelerate`，约1.5分钟。

## 7 文件

- `assets/`：七个资产、sidecar与两份证书，`summary.json`。
- `scripts/`：`make_assets.py`、`equivalence.py`、`red_controls.py`、`table.py`。
- `lf0c/`：`LF0cMain.swift`、`run-lf0c.sh`。`adapter/`：`AdapterCheckMain.swift`、`run-adapter-check.sh`。`dynamics/`：`LimitMain.swift`、`build.sh`、`run.sh`、`run-set.sh`、`summarize.py`、`phases.py`。
- `results/`：`equivalence-q67.json`、`red-controls.json`（含审查新增的R-S1a、R-S1b、R-S4）、`lf0c.json`（及`lf0c.json.head.json`）、`assets-table.md`与`.json`、`adapter-check.txt`、`limit-summary.md`、`limit-f995.json`、`limit-f985.json`、`limit-legacy.json`、`worldtests-green.log`、`p3m-gas-green.log`、`p3m-gas-red-RG7.log`。

## 8 限制与未决

1. 极限气量的跨形状差异（需求方确认）：Q68以1.x round的0.995为目标，统一后round接近1.x（5.27对4.88），其余形状的n_max/n_std为1.x的1.7到1.9倍（1.x这些形状用0.985），ΔP_max到120到172 kPa。按裁决七形状同一分数，本批照此实施；若需求方的意图是「各形状极限气量与1.x相当」，需另议。
2. 极限拉伸分数0.995是按P3-D1的暂定值（审查S3）。Q68要求在「局部充盈LF16、LF17与P3-D1充到极限」上核对收敛与牛顿预算，本批只做了P3-D1。建议编排者在局部充盈设计第9节的P3-D2a一行登记「LF9b凸性、LF3、各区域Λ二分在f接近1处的条件数按0.995重核」，P3-D2b一行登记「LF16、LF17按0.995重核」，任一失败时按Q68退到0.990、0.9925逐档试（重出七资产、重锚GS6-Q67与GS7-Q67与`Paths.q67LambdaFraction`）。本批没有改设计文档。颈部的动态鼓起、扎紧段收口的观感与目检也未做。
3. 结块三角上限按分数换算（1.4142），treble逐三角最大1.406，余量0.6%；七资产以外的合成输入syn-chole、syn-thinring与颈长扫描L14.00、L16.50不过C12（第3节），用户导入的细环、短颈形状可能因Q67颈部项被拒，是否放宽或改为报告待定。
4. `World.gasInputWork`在一段的输入非零但小于n的ulp时（斜坡最后一段，n1==n0）返回0·(0/0)=nan，只影响账本诊断；新资产的cycle中出现一次（round，frame 60），运行器按0记账并计数。`World.swift`不在本批改动范围。
5. Swift移植目录`results/`中的等价性、红控与产品规则结果是决策274第二轮生成器的归档，本批没有重跑`rerun_all.sh`（其中Python红控约18分钟）；第二轮输出可用`lambda_fraction=0.985, neck_max=False, rest_edges='normal'`与认证器`design=dict(lambda_fraction=0.985, neck_max=False)`（Swift为`--lambda-fraction 0.985 --no-neck-max`）重现。候选目录的`run_stage_a.py`、`run_stage_c.py`现在默认按SSF-Q67参数运行，重跑会覆盖其`results/`，须带上述参数。
6. P3-M红控与P3-D1、集成红控只做了干跑与RG7一条的实跑，全量红控由编排者跑。
7. donut的LF0c不适用；P3-D2接入六个环段时各段压力须取Ã（实际面积下含颈部的s0段λ(1)为6.86）。
8. `WorldTests.swift`的`Paths.q67LambdaFraction`是资产生成分数的副本，改分数时须同步。
9. 超λ_max的参考几何（审查S5，第2节第三张表）：0.995下rabbit-cookie颈身两条边（5.981、6.051）、donut颈部三条边（5.806到5.819）与treble孔附近五条主体边（5.807到5.838）相对放气态超过λ_max=5.8057，颈圈过渡带逐三角最大超1.2%到4.0%，有孔形状孔周主体三角更多（treble最大+13.5%）。0.985下只有rabbit-cookie的两条颈身边超。C12只报告。LF17「颈部边λ不超过λ_max」对rabbit-cookie、donut这类参考几何本身已超的形状是否按参考几何放宽（例如改为不超过参考max的该边拉伸），或要求生成器把颈部项的逐边不均压到λ_max以下，交编排者在P3-D2b前定。
10. C12主体项对有孔形状只报告（审查S4）：treble、donut的源项流主体不相似，认证器没有独立闭式，主体被篡改（如R-S4）时只有C5的孔位能抓到一部分。若要作门，需要认证器独立重建源项流主体，或以决策274第二轮资产为参照，本批未做。
11. 认证器在生成器模式下缺sidecar时C5的目标带与孔位检查照旧不运行（只要求孔面积为正），靠C7、C8失败使passedAll为假（审查S1）。balloonc或导入路径若只拿到资产，须用manual模式或带sidecar认证。

## 9 独立审查意见的处理（2026-09-25）

逐条核实，全部成立并已修改；认证器改动在Python与Swift同改，改后重跑了七资产生成与两种认证（`make_assets.py`，资产与sidecar逐字节不变，证书只新增字段、判定全同）、对照门（`equivalence.py`，`gatePassed`为真，最大差与改动前逐项相同）、静态红控（`red_controls.py`，原有八条的失败清单逐项不变，新增三条全红）与`table.py`。

|编号|级别|核实|处理与验证|
|---|---|---|---|
|S1|major|成立。Python`if mode == 'generator' and sidecar is not None and dz['neck_max']`与Swift`if gen, let sc = opt.sidecar`把C11、C12挂在sidecar下；用修改前的认证器（`git show HEAD`取出）不带sidecar认证颈部项减半与无颈部项的资产，七形状passedAll都为真|生成器模式下C11、C12在设计含颈部项或资产带`maxNeckDisplacement`时必做，不依赖sidecar；缺sidecar时C7、C8记为失败（`sidecarMissing`），`frameConstantsAtDesignDefault`为假，C11随之失败。新增红控R-S1a、R-S1b，七形状Python与Swift都红（C7、C8、C11、C12），passedAll为假。未改C5（第8节未决11）|
|S2|minor|成立。数字与`results/limit-summary.md`逐项核对无误；另发现上限32臂round、bunny、heart的toEmpty拆分0.995反而比0.985少1个，所以「增加10%到60%」只对notes、treble、rabbit-cookie成立|第5节读法第2条改为按阶段逐项对比，写明toStandard相同只因不超过f=0.5、toEmpty的负担随分数增加（未收敛提交合计+8%，round用满8次的段33对21）、仍未造成run失败；结论摘要与第5节判据一条同改|
|S3|minor|成立。本批只检查了P3-D1，硬化进不了Kernel，分配层与LF16、LF17未检验|0.995改称「按P3-D1的暂定值」；第5节加覆盖面说明；第8节未决2写明P3-D2a（LF9b凸性、LF3、Λ二分条件数）与P3-D2b（LF16、LF17）按0.995重核、失败按Q68逐档退，建议编排者登记到局部充盈设计第9节（本批没有改设计文档，避免与其它在跑分支冲突）|
|S4|minor|成立。七资产上`body269DevFromSSF`都是0.0；无孔形状`M_SSF`主体行对normal的相似残差不超过1e-13·a1，269尺度与1之差不超过1.1e-15，可作独立目标；有孔形状没有闭式|无孔形状改为门：269尺度与1之差不超过1e-3且相似残差不超过1e-3·a1；有孔形状只报告；原量保留为报告。新增红控R-S4（保净面积的主体行各向异性拉伸1%）：无孔五形状只有C12红，notes的269尺度差6.3e-4低于1e-3，只靠残差项抓到；修改前的认证器五形状passedAll为真|
|S5|minor|成立。逐边、逐三角读数与审查所列相同；0.985下rabbit-cookie的两条颈身边已超（最大5.990），不只是0.995的问题|C12新增只报告的`overLambdaMax`；第2节加第三张表（含0.985对照）；LF17的λ_max判据是否对参考几何放宽列为第8节未决9，交编排者|
|S6|minor|成立。审查所列的运行器之外，`candidate-coupled-material-step/`下还有几个运行器以`asset.masses`加权`rigidRemovedRMS`与`residualSpeedRMS`|第1.4节第1条改写并列出这些读者；`probe/AssetAdapter.swift`里同一说法的注释同改（只改注释）|

编排者需要重跑的：认证器与红控脚本的改动不涉及`Kernel.swift`、`World.swift`、`WorldGas.swift`、`P3GasMediumMath.swift`与`WorldTests.swift`的代码，`AssetAdapter.swift`只改注释，所以WorldTests、P3-M气体门、LF0c与极限动态没有重跑（结果不受影响）。全量红控照原计划由编排者跑；Swift移植目录的`rerun_all.sh`（含决策274第二轮的红控与`review_mutants.sh`）按第8节未决5未重跑，其中不带sidecar的生成器模式用例若存在，C7、C8的新失败是预期。
