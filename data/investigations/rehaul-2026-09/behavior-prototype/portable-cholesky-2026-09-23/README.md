# 决策273可移植稀疏Cholesky：S1实现、数学门与真实系统对照

日期2026-09-23，Claude Opus 5.5，worktree分支`claude/v2-portable-cholesky-2026-09-23`（基点main `517ffbc`）。决策273裁决产品内核改用确定且不依赖Accelerate的可移植稀疏Cholesky。本目录记录data原型里的实现`PortableSparseCholesky.swift`、它的独立数学门`PortableCholeskyTests.swift`、`Kernel.swift`的后端接入，以及在真实Kernel与World求解上与Accelerate单线程的对照。结论只限下文列出的夹具、资产与场景；计时全部与另一条轨（世界接触第二阶段）并发运行，只能作量级参考，空闲时用「复现」一节的命令重跑。

提交：WIP保存`3d2b6a0`（前一实现者中断时的未验证产物）；复核修正`2ed7084`（测试退出码、消去树一致性检查、P10、run-math.sh判红口径与路由对照、harness计时拆分）；本README与按`2ed7084`重跑的全部日志为其后的提交。

## 实现

**接口**（只`import Foundation`，可原样移入`Sources/BalloonCore`）：`PortableSparseCholesky(dimension:columnStarts:rowIndices:)`做符号分析，输入与Kernel一致：下三角CSC，`columnStarts: [Int]`，`rowIndices: [Int32]`，每列以对角开头、行号严格升序，结构不合法时抛`invalidStructure`；`factorize(values:) -> Bool`按输入slot顺序接收数值做数值分解；`solve(_:)`单右端，`solve(rightHandSides:)`多右端，`solve(sparseRightHandSides:)`接收（原始索引、值）列表形式的稀疏右端，重复索引取最后一个值，与Accelerate路径`vector[dof] = value`的稠密构造一致。

**符号分析**（每个pattern一次，结果全部预分配在结构体里）：

1. 排序：显式消元图上的最小外部度排序。先把相邻且闭邻域相同的列合并为加权超变量（同一粒子的x、y两个DOF通常如此），加权度超过`max(16, 10*sqrt(n))`的稠密节点移出图并按索引排到最后；二叉堆按（度、节点号）取最小，过期项按度不符跳过，因此平局一律取小索引。消去一个超变量后，它的邻居各自与其团做有序归并得到新邻接并重算精确外部度。这不是AMD的近似度与元素吸收，而是确定的精确最小度，代价见真实系统一节。
2. 按排序置换得到下三角CSC，并为每个元素记下它取值的输入slot（`matrixSourceSlots`），数值分解时直接按slot取值，不经任何查表。
3. Liu的带路径压缩虚祖先的消去树；按子节点与根的索引升序做深度优先后序，把后序并入置换后重建矩阵与消去树（后序不改变填充，使每个父节点编号大于子节点）。
4. L的模式：逐行沿消去树的行子树（Liu的row subtree）两遍，第一遍计数、第二遍填充，行号自然升序，代价O(nnz(L))；没有另做Gilbert、Ng、Peyton的近线性列计数，因为本规模下行子树遍历已远小于排序耗时。路径在到达行k之前碰到根时抛`inconsistentEliminationTree`，保证错误的消去树变成可检测的失败而不是越界。

**数值分解**：左视（left-looking）逐列，按George与Liu的行链表找出所有对第j列有贡献的前列，每列在稠密scatter向量上累减`L(:,k)*L(j,k)`后开方与除法。主元非正或非有限时立即返回false，不做任何扰动或正则化；失败后符号分析仍可复用，下一次成功分解前不允许求解。没有做超节点：真实矩阵n为356到1296，nnz(L)为4066到27936，平均每列11到24个非零，稠密块很小，逐列左视数值分解已与Accelerate单线程同量级（见真实系统一节）。

**求解**：前代按列、回代按行；稀疏右端只在消去树可达集上做前代（可达集排序后即拓扑序），回代全量，结束后把可达集上的共享工作向量清零。数值路径不遍历Dictionary或Set，不用线程，不显式调用`fma`或`addingProduct`，所有求和顺序由pattern与排序唯一确定。跨进程逐位相同在本机成立（见数学门）；不同CPU架构或Windows上是否逐位相同未测。

**Kernel接入**（`Kernel.swift`相对基点51行增、3行删，`World.swift`未改）：新增`SparseBackend`，由环境变量`BALLOON_SPARSE_BACKEND=accelerate|portable`在进程内首次使用时选定，未设置时为accelerate，其它值直接报错；`GlobalSparsePattern`加`portableFactorization`字段；`makeGlobalSparsePattern`在pattern（CSC与slot）装配完成后按后端做Accelerate符号分解或portable符号分析；`solveSparsePositiveDefinite`的值累加不变，portable分支对baseGradient做稠密求解、对每条低秩行做稀疏求解，其后的小稠密Schur补与残差抽成两后端共用的`completeSchurSolve`，代码与基点逐字相同。`World.swift`与`Kernel.step`里的`SparseCleanup`都以`if let symbolicFactorization`为条件，portable下该字段为nil，自然跳过，所以不需要改动；pattern仍按基点的方式每次step（World为每个island段）重建一次，并在该step的全部子步与outer迭代间复用，没有引入跨step缓存或全局可变状态。

**其余Accelerate用途**：`Kernel.swift`、`World.swift`与`WorldTests.swift`只用Accelerate的稀疏求解族（`SparseFactor`符号与数值两种、`SparseSolve`、`SparseCleanup`及`SparseMatrixStructure`、`SparseAttributes_t`、`SparseMatrix_Double`、`DenseVector_Double`、`SparseOpaqueSymbolicFactorization`），没有稠密LAPACK、BLAS、vDSP或vForce。`Kernel.swift`与`World.swift`另有`import Darwin`，实际只用到C标准库的`clock()`与`CLOCKS_PER_SEC`，Foundation在Linux与Windows上同样提供。移入BalloonCore时删去accelerate分支、`import Accelerate`与`import Darwin`即可只依赖Foundation。

## 数学门

`math/run-math.sh`从工作树重建全部二进制并写日志，以下数字来自按`2ed7084`的重跑。`PortableCholeskyTests`只与`PortableSparseCholesky.swift`一起编译、不加`-framework Accelerate`，`math/linked-libraries.log`记录它只链接libSystem、Foundation与Swift运行库；`math/static-check.log`记录两个文件只`import Foundation`，实现文件中Dictionary、Set、Thread、Dispatch、fma、addingProduct、Accelerate、Darwin、Glibc的代码行为0。任一门失败时测试以状态1退出。

|门|内容|结果（`math/green.log`）|
|---|---|---|
|P1|n=0与n=1：分解、稠密与稀疏求解，n=1主元0与-1失败|通过|
|P2|二维网格Laplacian（9x7单DOF、8x6双DOF块耦合、20x15无对角）：置换合法、nnz(L)、消去树与每列模式等于置换后稠密布尔消元，解对稠密Cholesky|nnz(L)为398、1036、2577；与稠密解相对差≤1.53e-15，相对残差≤1.36e-15|
|P3|10x8双DOF网格加两条全稠密行|两条稠密行排在最后；nnz(L)=2372，相对差1.99e-15，残差7.2e-16|
|P4|箭头（n=40）、带宽3带状（n=60）、三块交错编号的块对角加孤立点（n=29）|箭头无填充（nnz(L)=nnz(A)=79）；块对角得到4棵树；相对差≤3.7e-15|
|P5|同一pattern换四组值复用符号分析；每轮与重新分析逐位比较；负对角失败后再成功|四轮相对差≤2.8e-15，复用与重新分析的因子与解逐位相同|
|P6|不定、整数权路径Laplacian（半正定，任何排序都有精确零主元）、秩亏2x2块、结构零对角、NaN、对角与非对角+inf|全部返回失败|
|P7|9条稀疏右端（含重复索引与空右端）等于同值稠密求解；4条稠密多右端等于逐条单右端；逆序求解逐位相同|全部相等，对稠密oracle最大相对差1.43e-15|
|P8|缺对角、列不以对角开头、行降序、行越界、columnStarts长度错|5种全部拒收|
|P9|同一进程内两次独立分析与分解、重复求解|3个矩阵的排序、因子与解逐位相同|
|P10|自然序下的消去树、L模式与后序，不经排序与整条分析流程|3个夹具等于暴力消元，后序是合法拓扑序|

跨进程逐位（`math/determinism.log`）：同一二进制两个进程各写一份决定性集合（15x11双DOF网格、带两条稠密行的10x10双DOF网格、块对角）全部因子值与解的十六进制位模式，共9944行，两份逐字节相同。

红控（`math/red-summary.log`与`math/red-R*.log`，判红口径：至少一条FAIL、RESULT的failed大于0且进程以非零状态退出；WIP版本的测试失败时仍以0退出，R3在L模式构造中越界崩溃，已分别修正为退出码1与抛错，并补了P10）：

|红控|注入的错误|结果|
|---|---|---|
|R1|逆置换写成置换本身|5项FAIL（P2、P3、P4报逆置换，P5误差0.57，P7稀疏解不等于稠密解）|
|R2|L模式漏掉第一个填充元|6项FAIL（nnz(L)少1，P5误差0.020，P7对oracle差0.029，P10自然序nnz(L)少1）|
|R3|Liu算法在路径每一步都改写父节点|8项FAIL（抛`inconsistentEliminationTree`；P10直接报消去树与暴力消元不同）|
|R4|去掉主元正性检查，只查有限|2项FAIL（P1的n=1非正主元、P6半正定路径Laplacian未失败）|
|R5|稀疏多右端求解后不清零共享前代向量|1项FAIL（P7第2条稀疏右端不等于稠密解）|

**KernelTests与WorldTests在两种后端下**（`math/backend-comparison.log`）：基点`517ffbc`与工作树都在`SWIFT_DETERMINISTIC_HASHING=1`下运行，以固定W2里legacy接触评估依赖的Dictionary种子，因此日志可不加掩码逐行比较；Swift按最短往返形式打印double，行相同即其中每个数逐位相同。基点WorldTests两次运行0行不同。

|套件|基点|accelerate（默认）|portable|
|---|---|---|---|
|KernelTests|59/59|59/59，与基点0行不同|59/59，与基点0行不同|
|WorldTests|26/26|26/26，与基点0行不同|26/26，与基点12行不同|

KernelTests只打印PASS与FAIL名，不打印数值，所以它的「0行不同」只说明两种后端的通过集合相同，不说明数值相同，这正是编排者指出的疑点。为确认portable确实在测试的求解路径上，run-math.sh加了两个路由对照（`math/routing.log`）：`routing-count.diff`让每次portable数值分解向stderr写一行，`routing-fail.diff`让每次非空的portable数值分解失败。结果：accelerate后端下两套件的portable分解次数都是0，路由失败版也全过；portable后端下KernelTests调用portable分解61次（多为n=2、6、8的小夹具），WorldTests调用1446次（最多的是n=34、352、68），路由失败版KernelTests 17项FAIL（`math/routing-fail-kernel-portable-failures.log`，含共享腔秩一解析三角、接触与共享面积低秩直接对照、隐式阻力与材料耗散等），WorldTests的W1报`factorizationFailed`后在W8强制解包处中止。环境变量确实生效，且两套件的稀疏求解都经过所选后端。

portable与基点不同的12行是W8、W12、W13、W14、W15、W17、W18、W19、W22、W23、W24、W26的数值字段，差异都在末几位，所有门照常通过。其中W8联合Schur夹具（质量2e-9kg、阻力1e-12的病态系统）的Schur相对残差从2.71e-11变为2.17e-10，门限1e-9，与稠密直接解的相对差从6.96e-11变为4.09e-11；其余如W12最小间隙6.477323369362373e-6对6.47732336936223e-6、W15质心速度比1.1292185620859185对1.1292185620807744。

**不设单线程**（`math/without-single-thread.log`）：去掉WorldTests开头的`VECLIB_MAXIMUM_THREADS=1`、使用默认随机哈希种子，portable两次运行26/26，W1（含「Kernel对自身副本逐位相同」的线程对照）通过，两次日志在掩去W2的三个种子相关字段后0行不同，且与第5段单线程、确定哈希下的portable日志0行不同；accelerate两次都是25/26，W1的「Kernel对自身副本逐位相同」线程对照失败（前一次运行中另见过notes第3子步1个粒子差6.7e-15）。portable后端下逐位门不再需要单线程环境变量。

## 真实系统对照

`real-systems/RealSystemMain.swift`用现有资产与271、272的装配方式驱动真实World步：round、treble、notes、donut各一只单球（normal材料态、共享膨胀参考只保留knot距离行、tau=0.04s、dt=1/120s、每帧2子步、阻力按270口径、round与notes质量按270与D2的审计值，treble与donut按round的总质量与乳胶质量比缩放），从地面上方2mm以0.3m/s横向速度落下，重力-9.81m/s²，跑48帧；以及D2(b)的两只round相距20mm、相对1m/s迎面相撞（零重力、阻力按资产），跑20帧，接触后两球合并为一个island，联合系统里有跨球低秩行。在指定帧，harness取提交状态与真实惯性目标装配该帧第一个outer迭代的`GlobalEnergySystem`与pattern（与World的`solveIsland`同一调用），分别用Accelerate（`VECLIB_MAXIMUM_THREADS=1`）与portable求解。单球走World的单体island，W1已证明它与`Kernel.step`逐位相同。结果`real-systems/systems.ndjson`（每个系统一行）与`real-systems/summary.json`，由`2ed7084`的代码产生（`run.log`首行的`+dirty`只来自同时重生成的math日志）。

|场景|捕获帧|n|nnz(A)下三角|nnz(L)|Accelerate因子最小存储（double个数）|K0行|低秩行|两解最大相对差|相对残差最大值Accelerate/portable|
|---|---|---|---|---|---|---|---|---|---|
|round单球|1、4、8、16、32、48|648|4468|13968|21059|3301|1到4|1.17e-14|7.3e-13/6.4e-13|
|treble单球|同上|764|5158|13238|19794|3721|1到3|1.56e-14|4.2e-13/2.0e-13|
|notes单球|同上|356|2278|4066|7399|1549|1到6|9.27e-15|2.4e-13/2.9e-13|
|donut单球|同上|970|6703|23007|32791|4957|1到3|1.02e-14|7.3e-13/1.0e-12|
|两只round联合|1、3、4、5、6、8、10、14、20|1296|8936|27936|42101|6602|2到16（最多14条跨球行）|2.18e-14|7.1e-13/1.1e-12|

「Accelerate因子最小存储」是符号分解报告的`factorSize_Double`字节数除以8，含超节点块内的显式零，不是nnz(L)，只能说明两者的因子规模同量级，不能据此比较两种排序的填充。面积行与接触行都在低秩Schur里，不进pattern；最长的低秩行有192到288个非零，与边界DOF数相当，应是共享腔面积行，它只进稀疏右端求解。

计时（与另一轨并发，每个系统15次取中位数，再对同一场景的各捕获取中位数；比值为portable除以Accelerate单线程）：

|场景|整次全局求解（值累加、分解、全部右端、Schur与残差）|纯数值分解|纯符号分析|pattern装配加符号分析|
|---|---|---|---|---|
|round单球|305/363us，1.17|112/141us，1.25|136/967us，7.27|4013/4993us，1.24|
|treble单球|231/248us，1.07|81/79us，0.97|107/647us，6.10|3658/4213us，1.17|
|notes单球|102/94us，0.93|32/18us，0.56|44/199us，4.48|1449/1628us，1.13|
|donut单球|348/452us，1.27|122/193us，1.54|149/1281us，8.43|4824/5964us，1.23|
|两只round联合|445/529us，1.19|153/205us，1.33|189/1460us，7.83|6542/8053us，1.20|

整步（`real-systems/steps/`，同一二进制按accelerate、portable交替各跑3轮，同一场景的帧数、outer总数与每帧stop原因两种后端完全相同）：

|场景|帧|outer总数|Accelerate CPU s（3轮）|portable CPU s（3轮）|中位数比|同后端3轮末态逐位相同|两后端末态最大位置差|
|---|---|---|---|---|---|---|---|
|round单球|48|317|0.838、0.899、1.032|0.877、1.107、1.190|1.23|两者都是|7.2e-15m|
|treble单球|48|361|0.941、1.197、1.341|1.189、1.278、1.298|1.07|两者都是|8.9e-16m|
|notes单球|48|333|0.394、0.522、0.520|0.509、0.537、0.459|0.98|两者都是|1.0e-15m|
|donut单球|48|341|1.214、1.419、1.646|1.659、1.622、1.714|1.17|两者都是|2.1e-15m|
|两只round联合|20|175|0.634、0.852、0.792|0.952、0.831、0.992|1.20|两者都是|8.9e-16m|

结论（限上述五个场景与本机并发条件）：两种后端的解相对差在1e-14量级，残差同量级，整步轨迹在48帧后仍只差1e-15m量级，outer迭代数与stop原因相同；整步CPU时间比为0.98到1.23，低于1.5倍目标。同一场景同一后端的3轮耗时相差可达40%，说明并发噪声大于后端差异，空闲重跑后比值才可作定量结论。瓶颈有两处。第一是portable的符号分析比Accelerate慢4.5到8.4倍（两只round为1.46ms对0.19ms，即每次pattern重建多约1.3ms）。用一次未入库的临时剖析（合成26x25节点双DOF三角网格，n=1300，nnz(A)=9346，每项20次取平均）分拆：排序单独约2.8ms（含首轮预热），整次分析约2.1ms，置换、消去树、后序与L模式合计约0.3ms，耗时几乎全在显式消元图上的最小度排序。pattern按基点方式每次step重建，这部分成本与outer迭代数无关。若要进一步压缩，下一步是带元素吸收与近似度的商图AMD，替换当前的显式图。第二个更大的耗时不属于Cholesky：Kernel自身用`Set`与`Dictionary`装配pattern与slot，每次重建约1.3到6.4ms（上表「pattern装配加符号分析」减去「纯符号分析」），两种后端都要付；按每帧outer迭代数（6.6到9次）乘整次全局求解耗时估算，它与每帧全部全局求解之和同量级或更大，属于后续产品化时另行处理的事项，本轮未动。数值分解在round、donut与两只round上慢1.25到1.54倍，notes与treble持平或更快；推测差距来自逐列标量循环相对Accelerate超节点稠密核的劣势，未单独剖析，在本规模下对整步的影响小于符号分析。

## 复现

- 数学门、红控、两种后端的KernelTests与WorldTests、路由对照与不设单线程：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/math/run-math.sh`，共15次编译，与另一轨并发时约4min。
- 真实系统对照与整步计时：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/real-systems/run-real-systems.sh [每个系统计时重复次数，默认15] [每后端整步轮数，默认3]`，与另一轨并发时约1min，写`real-systems/systems.ndjson`、`real-systems/steps/<后端>-<轮>.ndjson`、`real-systems/run.log`，最后调用`real-systems/analyze-real-systems.py`生成`real-systems/summary.json`。编排者空闲时用同一条命令重跑即可得到不与另一轨并发的计时。
- 单独编译可移植门：`swiftc -swift-version 6 -O -warnings-as-errors PortableSparseCholesky.swift PortableCholeskyTests.swift`（在`behavior-prototype/`下，不加Accelerate）。
