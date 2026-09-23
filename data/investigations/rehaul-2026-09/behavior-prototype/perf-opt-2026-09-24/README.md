# data原型World step不改数值的优化批次（编排者裁决10，任务P-OPT，2026-09-24）

按编排者裁决10，在data原型`Kernel.swift`与`World.swift`中正式实施性能剖析（`perf-profile-2026-09-24/README.md`）里四项不改数值的优化：pattern与符号分析按island拓扑缓存加无哈希构建（P）、线搜索已接受试探点的装配复用（R）、材料三角无临时数组装配（M）、排序扫描CCD宽相（C），并把账本、收敛后energyAfter、线性残差与段诊断改为可关（D）。基点为main`1098087`（决策273至277合入后），代码提交为`609ad36`与`6c1730a`（后者把缓存键改为只用精确键并去掉签名哈希，见「实施」P），性能对照与数学门均以`6c1730a`为准。`Sources`、`Tests`、`Package.swift`、`PortableSparseCholesky.swift`与`KernelTests.swift`未改。结论只限下述测试范围。

## 实施

**P：pattern构建与缓存。** `Kernel.makeGlobalSparsePattern`改为无哈希构建：键按列分桶，每列排序去重（与原来把Set按(column, row)排序得到同一有序键表），slot用列内二分查找，连续相同的行DOF表只展开一次；portable与Accelerate的符号分析调用不变。`World`新增`patternCache: WorldPatternCache`（每个World在构造时新建，值拷贝共享同一对象；不是进程全局单例），以精确键（稀疏后端、DOF数、阻力耦合、island布局的全部行DOF列表）查找，只有整个键相等才命中，最近使用的在前，容量`WorldConfiguration.patternCacheCapacity`（默认16，超出时淘汰最久未用并释放其Accelerate符号分解，World释放时释放全部）。portable后端的符号分析（排序、消去树、因子pattern、超节点）是`GlobalSparsePattern.portableFactorization`的一部分，随pattern一起缓存；数值分解在`solveIsland`的局部拷贝上进行（写时复制），缓存里的对象从不分解，所以结果与之前用过什么无关。容量0时每次重建并由调用方释放，即改动前的路径。`609ad36`曾先用确定的FNV签名快速排除再比较精确键；因精确比较本身按DOF数、行数、逐行的顺序比较，签名不省工作，按开发指引§2.4去掉（`6c1730a`）。

**R：装配复用。** 线搜索每个试探点做完整装配（改动前也是完整装配后只取能量），被接受的试探点的装配（系统与接触行计数）作为下一次outer的Newton系统，不再在同一位置重新装配；同一纯函数、同一输入，逐位相同。`WorldConfiguration.reuseAcceptedAssembly = false`恢复重新装配，只供逐位对照。

**M：材料装配。** `makeGlobalEnergySystem`的三角循环不再为每行建索引与梯度的临时数组：`triangleEntries`按顶点顺序直接构造jacobian，压缩阻抗形状能的梯度逐顶点累加，三条Hessian行展开写出，271冻结应变率改由定长的`TriangleFrozenStrainRateComponents`给出（`frozenStrainRate`改为包装它，表达式不变），`rows`预留容量。每个浮点运算的操作数与顺序不变。

**C：CCD宽相。** `BoundaryCCD.earliestContactFraction`与`earliestContactEvent`的全对循环改为`broadPhasePairs`给出的候选对：每条边的扫掠包围盒用与`sweptBoundsOverlap`相同的表达式，按min x排序扫描，候选对按(first, second)升序排序后原样执行原逐对代码（所有过滤、`sweptBoundsOverlap`与求根），因此只要不漏掉任何通过`sweptBoundsOverlap`的对，结果与平局规则都与全对循环逐位相同。边距论证（写在代码注释里）：逐对容差是256eps乘`pairLengthScale`，即下限sqrt(leastNormal)、两条边起止长度、两个i0节点起止距离与四个位移长度中的最大者；全局尺度取同一下限、同样表达式算出的全部边长与位移长度，以及全部扫掠盒的外包盒对角线；任一对节点的坐标差在精确算术下不超过外包盒的边长，IEEE舍入的减法、平方、求和与开方都是单调的，所以计算出的节点距离不超过计算出的对角线，256eps（2的幂，乘法精确）乘全局尺度不小于任一对的容差；maxX+margin的舍入对margin单调，所以落在容差内的对也落在边距内。因子1已足够，实现取`broadPhaseMarginFactor = 2`。非有限输入返回全部对。为让门能直接调用，`sweptBoundsOverlap`、`pairLengthScale`与`scaledCoordinateTolerance`由private改为internal，内容不变。

**D：诊断开关。** `WorldConfiguration.diagnostics: WorldDiagnostics`，data默认`.all`，四个开关：

|开关|关闭时省去的计算|关闭时的字段值|
|---|---|---|
|`ledger`|`segmentLedger`（端点外功、路径外功、阻力与材料耗散，每段两次完整装配）、`inputWork`（gasInputWork与handWork）、窗口重分段跳变`resampleEnergy`|上述字段为NaN，`ledgerCPUSeconds`为0|
|`convergedEnergy`|收敛那次outer为报告`energyAfter`做的完整装配|该outer的`energyAfter`为NaN|
|`linearResidual`|每次线性求解后的残差核对（`solveSparsePositiveDefinite(residualCheck:)`）|`linearResidualNorm`与`relativeLinearResidual`为NaN|
|`segmentState`|每段的`contactState`（全体接触行数与最小间隙）、动量、抓力与面积残差读数|行数为0，间隙为nil，动量为NaN，`grabForces`与`areaResiduals`为空|

这些量都不反馈到状态、步长、接受或提交。关闭`ledger`时`inputWork`里「抓取只经记录的事件换顶点或柔度」的precondition也不再执行。`.none`四个全关；性能对照的诊断关闭臂保留`segmentState`（剖析harness的两球相撞按段诊断的跨球间隙判分离）。

## 逐位不变的证据

**KernelTests与WorldTests。** 全量`math/run-math.sh`（见「门与红控」）以`6c1730a`的工作区重跑。基点日志由`1098087`的三个源文件与同一`WorldTests.swift`（当时未改）编译得到，两种后端、有无`SWIFT_DETERMINISTIC_HASHING=1`各一份。结果：KernelTests两种后端59/59，日志与基点逐字相同；WorldTests两种后端50/50，W1至W45的输出行与基点逐行相同，只有W2一行在默认哈希下每次运行不同（有意保留的旧266实现对照，遍历Dictionary，第二阶段与P3-0的README已注明），`SWIFT_DETERMINISTIC_HASHING=1`下W1至W45与基点完全相同。

**新门。**

|门|内容|结果|
|---|---|---|
|W46|(i)无哈希构建与1098087的Set/Dictionary构建（逐字复制在WorldTests里）在28个输入上数组逐项相同：两只round的island、带抓取阻力与3个固定粒子的round、localCells的notch、24组随机行表（含重复行与空行）、空系统；(ii)两种后端下缓存命中与重建的pattern数组、portable符号分析数组逐项相同，命中pattern的求解（解与残差）与新建pattern的求解逐位相同，中间穿插别的键后再命中仍相同；(iii)只差一个键分量的键各得各的pattern：同形状（DOF数、阻力、行数与行宽）但抓取行在另一顶点、同一行表但无阻力耦合、同一键换后端，10次查找5命中5未命中；(iv)容量2时按最久未用淘汰、重建，容量0不保留|全部成立|
|W47|共用场景（两只fan带tau 0.04、阻力与随fill变化的腔目标，落向地面并相向接触，右侧墙向左移动，fan 0的抓取目标每帧移动并在第4帧换到另一顶点，fan 1从第2帧起充气；10帧每帧2子步）：默认、缓存容量0、不复用装配、两者都关、缓存容量1五种配置的全部提交状态、每段求解字段与全部诊断字段逐位相同；每次接受步之后的下一次outer的energyBefore逐位等于上一次报告的energyAfter；缓存命中多于未命中，第4帧换抓取顶点时发生未命中|94个相邻outer对全部相等；18命中2未命中，换顶点那帧1次未命中|
|W48|(i)400组构造：两条共线边，远端i0节点跨满整个外包盒（全局尺度等于该对尺度，边距只由因子决定），间隙取该对容差的0到2.5倍，沿x或y、一半带位移，另加一条旁边的边；每一对通过`sweptBoundsOverlap`的对都在宽相里，候选对唯一且升序，端到端`earliestContactFraction`与全对循环逐位相同；并核对夹具的灵敏度：有只靠容差才相交的对、有半个边距会漏掉的对、有检出的接触；(ii)平局：两份二进制精确的点撞线段副本在同一分数1/2相撞，编号小的一份放在x大处（扫描后遇到），`earliestContactEvent`仍取编号小的一对|构造对292，只靠容差255，半边距会漏206，比较的接触287；平局取点0与边(2,3)|
|W49|W47的场景在`.none`、只关账本、只关收敛能量、只关残差、只关段诊断五种配置下，每帧stateHash（全部位置与速度的位模式）、提交状态与求解字段都与全开逐位相同；全关时outer的其余字段逐位相同，energyAfter只在收敛的最后一次outer为NaN，残差在做过求解处为NaN，段的诊断字段都取关闭值；并核对场景确实用到账本、地面与跨球接触|全部成立，收敛outer 17次|
|W50|与基点逐位相同的哈希：真实round（阻力、tau、抓取、部分固定粒子、扰动位置）在两种形状能、两种面积耦合、有无自接触下的全部装配输出；两种面积耦合的K0 pattern数组；两种后端的求解；两只round的边对CCD分数与事件；W47场景的全部帧记录与末态stateHash（按所选后端）。常数由同一函数以`-D GOLDEN_BASE`对1098087源码编译运行得到|两种后端全部相同|

**红控。** R1至R74是P3-0的故障，按当前World.swift重生diff，改动行与P3-0的diff逐行相同；R65至R68的改动行进了新的`if diagnostics.segmentState`块，多缩进一层，文字相同。本批新增：

|红控|故障|变红的门|
|---|---|---|
|R75|缓存键缺后端与阻力耦合|W46|
|R76|缓存键只比较行宽（形状），不比较行内容|W46、W47、W50|
|R77|下一次outer复用当前outer的系统（错一步）|W1、W14、W15、W22至W24、W26、W30、W33至W37、W41至W43、W45、W47、W49、W50|
|R78|下一次outer复用线搜索第一个试探点而非被接受者的装配|W1、W47、W50|
|R79|宽相边距因子2改为0.5|W48|
|R80|宽相候选对不排序（按扫描顺序）|W25、W48|
|R81|关闭收敛能量时连同最后一次修正一起跳过|W49|
|R82|关闭残差时在低秩Schur补之前返回|W49|
|R83|材料jacobian中一个顶点的x与y条目互换|W8、W14、W15、W23、W26、W33至W35、W43、W45、W49、W50|
|R84|冻结应变率剪切残差改为分配到和的两项（同值、不同舍入）|W50|
|R85|pattern构建在行宽相同就复用上一行的slot|W8、W14、W15、W23、W33、W34、W43、W45至W47、W49、W50|

全量run-math（`6c1730a`，2026-09-24 04:47至05:23，36分钟，1分钟负载4.3至7.0，同机有其它轨）中R1至R85全部变红；R1至R74各自仍使它们在P3-0日志里变红的每一个门变红（脚本逐个比较FAIL集合，没有一个门丢失），其中22个另使新门W47、W49或W50变红（这些门的场景与哈希对状态、帧记录与诊断逐位敏感，例如R66至R68改的抓力与面积残差进了W50的场景哈希）。R75至R85变红的门见上表，与单项自测一致。

**剖析场景逐帧哈希。** 见「性能对照」：优化臂在7个场景的每一帧recordHash都与1098087相同，诊断关闭臂每一帧stateHash相同。

## 性能对照

**方法。** `rerun-perf.sh`一次一个进程依次跑三臂，每臂7个剖析场景（与`perf-profile-2026-09-24`相同：`cost-1/2/3/5`、round与treble落地、两球相撞`rebound-0.04-2`，dt=1/120s每帧2子步）：base为`1098087`的源码，opt为`6c1730a`（诊断全开），diagoff为同一opt二进制加`PERF_DIAGNOSTICS=off`（关`ledger`、`convergedEnergy`、`linearResidual`，保留`segmentState`）。harness是剖析的`ProfileMain.swift`副本（见其文件头，只多诊断开关与NaN写成字符串），空profiler，`VECLIB_MAXIMUM_THREADS=1`。portable（产品路径，决策276）跑两轮r1、r2，Accelerate跑一轮r1。负载：每个run前后的`uptime`记在各臂`load.log`，1分钟负载3.6到5.7，同机有其它轨。核心类型：与剖析相同，进程在性能核与能效核之间跳变，所以工作量以总退休指令数之比为主要指标；时间同时给全部帧（按审查意见，不只挑性能核帧）与性能核帧（每帧周期数除以线程CPU不低于3.6GHz）：各轮合并时每帧取各轮的中位（性能核帧只取落在性能核上的那些轮），再取中位与99分位，比为与base同帧之比的中位。完整表格见`tables.md`（`compare-perf.py`生成，数据在`perf-summary.json`与`results/`）。

**逐帧一致与指令。** 7个场景的每一帧，opt的recordHash（去掉计时字段的帧记录）都与base相同，diagoff的stateHash（全部位置与速度的位模式）都与base相同，帧记录除计时外只在账本字段（外功、路径外功、阻力与材料耗散、能量残差及其累计）与最大线性相对残差上不同（以2只为例逐键核对）；两种后端、两轮portable都如此。每帧指令为base臂中位，比为全场景总指令之比（portable两轮的比相差不超过0.001，表中取r1）：

|场景|base指令/帧（百万，portable）|opt|diagoff|指令比opt（portable；Accelerate）|指令比diagoff（portable；Accelerate）|
|---|---|---|---|---|---|
|1只|274|108|72|0.394；0.392|0.265；0.254|
|2只|591|227|152|0.386；0.383|0.259；0.249|
|3只|1011|404|282|0.412；0.402|0.305；0.289|
|5只|2730|1038|815|0.421；0.407|0.349；0.333|
|round落地|274|108|72|0.395；0.392|0.265；0.254|
|treble落地|323|124|80|0.388；0.395|0.255；0.257|
|两球相撞|555|220|145|0.410；0.404|0.284；0.269|

与剖析原型的组合臂一致（原型P加R加C加M为0.39至0.42倍，再加D为0.27至0.36倍；本批diagoff另关了线性残差，略低）。

**portable每帧线程CPU（两轮合并）：**

|场景|全部帧中位/p99 ms（base；opt；diagoff）|全部帧逐帧比中位（opt；diagoff）|性能核帧中位/p99 ms（帧数；base；opt；diagoff）|性能核配对比（帧数；opt；diagoff）|
|---|---|---|---|---|
|1只|12.9/13.8；4.2/5.4；3.4/4.2|0.33；0.27|12.9/13.6（240）；4.1/4.6（236）；不足20帧（14）|0.33（236）；-|
|2只|28.1/31.7；10.9/12.7；7.5/8.7|0.39；0.27|27.8/30.0（240）；9.5/12.8（90）；6.4/6.7（91）|0.34（90）；0.23（91）|
|3只|49.9/99.1；19.2/46.0；12.9/49.4|0.37；0.26|48.7/97.1（240）；17.2/45.9（162）；11.7/39.3（200）|0.35（162）；0.25（200）|
|5只|124.1/240.1；48.1/140.8；39.4/132.7|0.41；0.30|121.2/224.4（237）；38.2/98.7（121）；29.9/89.0（95）|0.36（121）；0.28（95）|
|round落地|14.1/21.6；4.9/8.1；3.2/6.3|0.35；0.23|13.8/19.1（231）；4.5/7.7（167）；3.0/5.9（234）|0.33（158）；0.22（225）|
|treble落地|16.4/24.0；5.6/9.0；3.8/8.2|0.34；0.23|16.2/23.5（238）；5.2/8.6（238）；3.4/6.7（195）|0.32（236）；0.21（193）|
|两球相撞|29.5/57.8；11.2/30.7；6.2/24.6|0.38；0.21|27.8/57.8（65）；9.2/28.4（28）；6.0/23.2（69）|0.34（24）；0.22（65）|

Accelerate单线程一轮（`tables.md`）：opt全部帧中位1只5.7ms、5只45.2ms（base 13.5与147.3ms），diagoff 3.0与38.4ms；base的round落地、treble落地与两球相撞没有性能核帧，性能核配对比只在部分场景可算。

**解读。** 不改数值的四项合起来，指令降到0.39至0.42倍，时间（全部帧逐帧比）0.33至0.41倍、性能核配对比0.32至0.36倍，与剖析原型一致；再关账本、收敛能量与残差，指令0.26至0.35倍，时间0.21至0.30倍。对8.33ms预算（每帧2子步，还须给气体与渲染留余量），opt的全部帧中位：单球4.2至5.6ms（约为预算的一半到三分之二），2只10.9ms、两球相撞11.2ms（约1.3倍），3只19.2ms（p99 46ms），5只48.1ms（p99 141ms，约6倍）；性能核帧上单球4.1至5.2ms、2只9.5ms、5只38.2ms（p99 98.7ms）。关诊断后单球3.2至3.8ms、2只7.5ms、两球相撞6.2ms、3只12.9ms、5只39.4ms。剖析README的结论不变：单球进入预算，多球仍需结构性工作（扁平行存储、减少outer、分离岛并行与成本上限的合同），opt全部帧的中位比只取性能核帧高2%到26%（5只最高），p99在5只高43%（140.8对98.7ms），这正是审查指出只报性能核帧偏乐观之处。

## 限制

- 逐位相同只在上述门、7个剖析场景与本机（Apple M5、macOS、同一编译器）上证明；跨CPU架构、编译器版本与Windows未测。
- 缓存不是线程安全的，World的值拷贝共享同一缓存对象（data原型没有跨线程用法）；产品移植时缓存应放在World或线程内并保持精确键。缓存只随查找淘汰，容量16是固定值，多球大量不同拓扑时的内存与命中率未测。
- R在线搜索回退时对被拒的试探点也做完整装配，与改动前相同（改动前只取能量，但计算的是同一完整装配）；只算能量的装配是另一项优化，未做。
- C的边距论证依赖IEEE舍入的单调性与`Vec2.length`为sqrt(x*x+y*y)；W48的构造只有共线边对与少量边，一般几何上的不漏检由W1至W45、W50与7个剖析场景的逐位相同间接覆盖。
- 诊断关闭时省去的量在产品里若要显示或记录须按需计算；关闭`ledger`也省去了`inputWork`里的一条precondition。
- 性能对照与数学门同机并发的其它轨未隔离，负载见各臂`load.log`；未测多岛并行、扁平行存储、收敛判据与低秩行并入K0（剖析README已列为结构性工作）。

## 复现

- 数学门：`bash data/investigations/rehaul-2026-09/behavior-prototype/perf-opt-2026-09-24/math/run-math.sh`（全量本机约36分钟；`RED_LIST="R75 R80"`只跑指定红控，`SKIP_GREEN=1`跳过绿门），日志写在`math/`。
- W50常数：以1098087的`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`与本批`WorldTests.swift`加`-D GOLDEN_BASE`编译，两种后端各运行一次，首行即哈希。
- 性能对照：`OPT_COMMIT=6c1730a TAG=<轮> BACKENDS="portable accelerate" bash data/investigations/rehaul-2026-09/behavior-prototype/perf-opt-2026-09-24/rerun-perf.sh`（一次一个进程，逐场景增量写`results/<臂>-<后端>-<轮>/`），`python3 .../perf-opt-2026-09-24/compare-perf.py --rounds <轮> > .../tables.md`生成`perf-summary.json`与本文表格。`ProfileMain.swift`是剖析harness的副本，只加了诊断关闭开关（`-D PERF_OPT`且`PERF_DIAGNOSTICS=off`）与非有限浮点写成字符串。
