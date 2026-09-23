# 决策273可移植稀疏Cholesky：实现、数学门、真实系统、动态A/B与计时

日期2026-09-23，Claude Opus 5.5，worktree分支`claude/v2-portable-cholesky-2026-09-23`（基点main `517ffbc`）。决策273裁决产品内核改用确定且不依赖Accelerate的可移植稀疏Cholesky。本目录记录data原型里的实现`PortableSparseCholesky.swift`、它的独立数学门`PortableCholeskyTests.swift`、`Kernel.swift`的后端接入、在真实Kernel与World求解上与Accelerate单线程的对照、动态run的逐帧A/B，以及分阶段计时和一轮性能优化。结论只限下文列出的夹具、资产、场景与runner；计时全部与另一条轨（世界接触第二阶段）并发运行，只能作量级参考，空闲时用「复现」一节的命令重跑。

提交：S1的WIP保存`3d2b6a0`、复核修正`2ed7084`、日志与README`cb50d96`；S2先提交动态A/B与分阶段计时工具及其在S1代码上的优化前基线`0bee23f`，再提交一轮优化（近似最小度排序、超节点数值分解、多右端成块求解）及按优化后代码重跑的全部门与计时`8f08258`；其后的提交按独立审查与对抗核验逐条修复（见「审查与修复」一节）。

## 实现

**接口**（只`import Foundation`，可原样移入`Sources/BalloonCore`）：`PortableSparseCholesky(dimension:columnStarts:rowIndices:)`做符号分析，输入与Kernel一致：下三角CSC，`columnStarts: [Int]`，`rowIndices: [Int32]`，每列以对角开头、行号严格升序，结构不合法时抛`invalidStructure`；`factorize(values:) -> Bool`按输入slot顺序接收数值做数值分解；`solve(_:)`单右端，`solve(rightHandSides:)`多右端，`solve(sparseRightHandSides:)`接收（原始索引、值）列表形式的右端，重复索引取最后一个值，与Accelerate路径`vector[dof] = value`的稠密构造一致。

**符号分析**（每个pattern一次，结果全部预分配在结构体里）：

1. 排序：商图上的近似最小度（按Amestoy、Davis、Duff 1996的方法自行实现）。消去的超变量p变成元素，其变量表Lp是p的变量与p所邻各元素的变量之并，这些元素被吸收进p；Lp中每个变量删去被吸收的元素和Lp内的变量、加入p；此后元素表与变量表都相同的Lp变量合并为加权超变量（同一粒子的x、y两个DOF，以及之后更大的组），候选按列表和的哈希分组、再按集合逐一比较；每个Lp变量的度取近似外部度min(剩余权重-|i|, d_i+|Lp\i|, |A_i|+|Lp\i|+Σ|Le\Lp|)，|Le\Lp|为0的元素直接吸收（aggressive absorption）。下一个主元取最低非空度桶的表头（后入先出），度超过`max(16, 10*sqrt(n))`的节点移出图并按索引排到最后。所有节点表存在一个整数工作区里，新元素追加在末尾，Lp变量的表原位重写且不会变长。每一步都是pattern的确定函数，所以排序确定。S1用的是显式消元图上的精确最小外部度，S2的scratch剖析（未入库）显示它占符号分析的68%到80%，因此替换（见「计时」一节的优化）。
2. 按排序置换得到下三角CSC，并为每个元素记下它取值的输入slot（`matrixSourceSlots`），数值分解时直接按slot取值，不经任何查表。
3. Liu的带路径压缩虚祖先的消去树；按子节点与根的索引升序做深度优先后序，把后序并入置换后重建矩阵与消去树（后序不改变填充，使每个父节点编号大于子节点）。
4. L的模式：逐行沿消去树的行子树（Liu的row subtree）两遍，第一遍计数、第二遍填充，行号自然升序。路径在到达行k之前碰到根时抛`inconsistentEliminationTree`，保证错误的消去树变成可检测的失败而不是越界。
5. 基本超节点（fundamental supernode）：列j+1是j的父节点、是j唯一的子节点且比j少一行时并入j的超节点；这样超节点内各列共享其下方的行，L的模式与逐列时完全相同，没有显式零。真实系统上超节点平均宽2.5到3.0，大多数宽2（x、y一对），顶部分隔集处最宽12到30。

**数值分解**：超节点左视（left-looking）。对每个超节点J按顺序：各列先填入输入值；每个行落在J列范围内的前序超节点K，把K在J及其以下的行与K在J以内的行形成的稠密块L(r,K)L(c,K)ᵀ按列主序累加好，再一次性散射减进J（散射次数从逐列时的每个前序列一次降为每个前序超节点一次）；最后在J内部逐列做稠密左视分解。前序超节点按George、Liu以及Ng、Peyton的链表方式挂在其下一个目标超节点上。主元不是有限正数（0、-0、负数、NaN或+inf）时立即返回false，不做任何扰动或正则化，也没有零容差；失败后`isFactorized`为false，符号分析仍可复用，下一次成功分解前不允许求解，成功后的因子与解和重新分析逐位相同（P5检查）。

**与Accelerate的主元差异**（`math/accelerate-pivot-probe.log`，Accelerate单线程）：主元为0、-0、-1e-300、NaN、奇异2x2以及非对角为NaN或+inf时两者都失败，1e-300、5e-324与[[1,1],[1,1+4.4e-16]]两者都成功，Accelerate同样没有零容差。唯一的不同是+inf主元：portable一律有意拒绝，Accelerate在部分输入上接受并给出有限解，本机这次运行中1x1的[+inf]、diag(+inf,2)、中间对角为+inf的3x3路径、[[+inf,1],[1,2]]与[[2,1],[1,+inf]]都返回成功；独立核验者自己的harness上后两个2x2返回失败，所以Accelerate是否接受与输入和调用方式有关，不能当作确定的规则。当前Kernel里这一差异被掩盖（按代码阅读，未构造运行）：K0中出现+inf只能来自`inverseCompliance`为1/0，此时`addRow`使baseGradient同为inf或NaN，Accelerate分支的`isFinite`检查也返回nil，两后端都以`factorizationFailed`结束。日后若有梯度保持有限而刚度为+inf的调用者（例如当作罚函数的无限刚度钉），两后端会不一致，portable的失败是有意的。

**求解**：单右端前代按列、回代按行。四个及以上的多右端交织存成一块、一次扫过L，每个右端所经历的运算与次序和单右端求解完全相同，所以结果与逐条单解逐位相同（P7检查）；少于四个时逐条单解，阈值4来自一次并发下的实测（两只round联合与donut系统上三个右端成块已不比逐条快，四个起在多数测量中每右端快约30%）。稀疏右端展开为稠密向量后走同一路径：Kernel系统里一条低秩行的消去树可达集几乎覆盖全部主元，S1按可达集限制前代没有省下时间，而可达集的排序在单右端时反而占了大头。数值路径不遍历Dictionary或Set，不用线程，不显式调用`fma`或`addingProduct`，所有求和顺序由pattern与排序唯一确定。跨进程逐位相同在本机成立（见数学门）；不同CPU架构或Windows上是否逐位相同未测。

**Kernel接入**（S1完成，S2未改`Kernel.swift`与`World.swift`；`Kernel.swift`相对基点51行增、3行删）：`SparseBackend`由环境变量`BALLOON_SPARSE_BACKEND=accelerate|portable`在进程内首次使用时选定，未设置时为accelerate，其它值直接报错；`GlobalSparsePattern`加`portableFactorization`字段；`makeGlobalSparsePattern`在pattern（CSC与slot）装配完成后按后端做Accelerate符号分解或portable符号分析；`solveSparsePositiveDefinite`的值累加不变，portable分支对baseGradient做单右端求解、对全部低秩行做一次多右端求解，其后的小稠密Schur补与残差是两后端共用的`completeSchurSolve`，代码与基点逐字相同。`World.swift`与`Kernel.step`里的`SparseCleanup`都以`if let symbolicFactorization`为条件，portable下该字段为nil，自然跳过；pattern仍按基点的方式每次step（World为每个island段）重建一次，并在该step的全部子步与outer迭代间复用，没有引入跨step缓存或全局可变状态。S2只给`real-systems/RealSystemMain.swift`的入口加了3行`#if !PORTABLE_CHOLESKY_BENCH`，让`bench/BenchMain.swift`复用其场景构造。

**其余Accelerate用途**：`Kernel.swift`、`World.swift`与`WorldTests.swift`只用Accelerate的稀疏求解族（`SparseFactor`符号与数值两种、`SparseSolve`、`SparseCleanup`及`SparseMatrixStructure`、`SparseAttributes_t`、`SparseMatrix_Double`、`DenseVector_Double`、`SparseOpaqueSymbolicFactorization`），没有稠密LAPACK、BLAS、vDSP或vForce。`Kernel.swift`与`World.swift`另有`import Darwin`，实际只用到C标准库的`clock()`与`CLOCKS_PER_SEC`，Foundation在Linux与Windows上同样提供。移入BalloonCore时删去accelerate分支、`import Accelerate`与`import Darwin`即可只依赖Foundation。

## 数学门

`math/run-math.sh`从工作树重建全部二进制并写日志，以下数字来自审查修复后的重跑（实现代码与优化后相同，只改了类型注释）。每个测试进程都在时限下运行（数学门30s，KernelTests与WorldTests 900s），超时或陷入trap算失败；脚本最后把各门与红控的判定写进`math/gate-summary.log`，任一门不绿或任一红控不红时以状态1退出。`PortableCholeskyTests`只与`PortableSparseCholesky.swift`一起编译、不加`-framework Accelerate`，`math/linked-libraries.log`记录它只链接libSystem、Foundation与Swift运行库；`math/static-check.log`记录两个文件只`import Foundation`，实现文件中Dictionary、Set、hashValue、Hasher、Thread、Dispatch、fma、addingProduct、Accelerate、Darwin、Glibc的代码行为0。任一门失败时测试以状态1退出。

|门|内容|结果（`math/green.log`）|
|---|---|---|
|P1|n=0与n=1：分解、稠密与稀疏求解，n=1主元0与-1失败|通过|
|P2|二维网格Laplacian（9x7单DOF、8x6双DOF块耦合、20x15无对角）：置换合法、nnz(L)、消去树与每列模式等于置换后稠密布尔消元，解对稠密Cholesky|nnz(L)为396、1020、2527；与稠密解相对差≤1.43e-15，相对残差≤1.27e-15|
|P3|10x8双DOF网格加两条全稠密行|两条稠密行排在最后；nnz(L)=2306，相对差2.09e-15，残差7.0e-16|
|P4|箭头（n=40）、带宽3带状（n=60）、三块交错编号的块对角加孤立点（n=29）|箭头无填充（nnz(L)=nnz(A)=79）；块对角得到4棵树；相对差≤2.5e-15|
|P5|同一pattern换四组值复用符号分析；每轮与重新分析逐位比较；在输入slot 0与最后一个主元处各注入一次负对角：失败后`isFactorized`为false，再次成功后因子与解和重新分析逐位相同|四轮相对差≤2.44e-15，复用与重新分析的因子与解逐位相同；早与晚两次失败后都与重新分析逐位相同|
|P6|不定、整数权路径Laplacian（半正定，任何排序都有精确零主元）、秩亏2x2块、结构零对角、NaN、对角与非对角+inf|全部返回失败；对角+inf的失败是有意的，Accelerate在部分输入上接受+inf主元（见「实现」一节的主元差异）|
|P7|9条稀疏右端（含重复索引与空右端）等于同值稠密求解；4条稠密多右端（成块路径）等于逐条单右端；逆序求解逐位相同|全部相等，对稠密oracle最大相对差1.36e-15|
|P8|缺对角、列不以对角开头、行降序、行越界、columnStarts长度错|5种全部拒收|
|P9|同一进程内两次独立分析与分解、重复求解|3个矩阵的排序、因子与解逐位相同|
|P10|自然序下的消去树、L模式与后序，不经排序与整条分析流程|3个夹具等于暴力消元，后序是合法拓扑序|
|P11（S2）|排序质量：nnz(L)不超过稠密消元图上精确最小度（平局取小索引）的1.10倍，且小于自然序|9x7、8x6x2、20x15、12x10x2、10x8x2加两条稠密行为396/398、1020/1036、2527/2577、3816/3960、2306/2449（本实现/精确最小度），自然序605到11863|
|P12（审查后新增）|540个种子随机的无结构pattern（Erdos-Renyi族300个，另有随机图上的2-DOF块、带稠密行的环、以少数边相连的团、带长行的链各60个，n从5到200），每个都做P2的结构与数值检查，再做5条成块多右端对逐条单解逐位比较|全部通过，对稠密oracle最大相对差9.3e-16|

P2到P10对任何合法置换都检查结构与数值，所以一个仍给出合法置换、只是填充变坏的排序缺陷在它们之下是绿的，P11就是为此加的。P12是为超变量检测加的：P1到P11的网格、带状、箭头与块对角夹具从不出现「列表和哈希相同而内容不同」的候选（审查者的变异在33个真实系统上nnz(L)与解差也不变），scratch里的一次插桩计数（未入库）显示P12的Erdos-Renyi组有275次、2-DOF块组7次、长行链组2次走到集合比较的拒绝分支，带稠密行的环与相连的团为0次。把集合比较去掉（R7）后错误合并的超变量仍给出合法置换，结构与数值检查本身看不出，但近似度与度桶的不变量被破坏，Erdos-Renyi的前600个种子中有7个（第150、175、185、292、388、391、472个）因此越界trap，P12取300个以覆盖其中4个。

跨进程逐位（`math/determinism.log`）：同一二进制两个进程在随机哈希种子下各写一份决定性集合（15x11双DOF网格、带两条稠密行的10x10双DOF网格、块对角）全部因子值与解的十六进制位模式，共9577行，两份逐字节相同，sha256前缀`9a0a273c7469e510`与审查前相同。两份不同时`gate-summary.log`记FAIL、脚本以非零状态退出（审查前只写进日志），R8是它的红控。

红控（`math/red-summary.log`与`math/red-R*.log`，判红口径：进程以非零状态退出且没有failed=0的RESULT行，即有FAIL行、trap或超时；R8例外，它在单进程内全绿，判红口径是两个进程的dump不同；全部diff已按当前代码重新生成）：

|红控|注入的错误|结果|
|---|---|---|
|R1|逆置换写成置换本身|7项FAIL（P2、P3、P4、P12报逆置换，P5误差0.63，P7对oracle差1.45，P11填充618）|
|R2|L模式漏掉第一个填充元|7项FAIL（P2、P3、P4、P12的nnz(L)少1，P5误差0.019，P7对oracle差0.19，P10自然序nnz(L)少1）|
|R3|Liu算法在路径每一步都改写父节点|10项FAIL（抛`inconsistentEliminationTree`；P10直接报消去树与暴力消元不同）|
|R4|去掉主元正性检查，只查有限|3项FAIL（P1的n=1非正主元、P5最后主元处的负对角、P6半正定路径Laplacian未失败）|
|R5|成块多右端的回代对每个右端都读右端0的下方分量|2项FAIL（P7第2条稀疏右端不等于稠密解，P12成块第2个右端不等于单解）|
|R6|近似度漏掉元素项Σ\|Le\Lp\|，置换仍合法|1项FAIL（P11：9x7网格nnz(L)=468，超过1.10x398）|
|R7（审查后新增）|超变量候选只按哈希相等合并，不做集合比较|P1到P11通过，P12在Erdos-Renyi第150个种子处越界trap，状态133|
|R8（审查后新增）|相同哈希的超变量候选按每进程随机的`hashValue`排序|P1到P12在单进程内全过（状态0），两个进程的dump不同|
|R9（审查后新增）|分解失败后仍把`isFactorized`置true|1项FAIL（P5：早失败后因子仍标为可用）|
|R10（审查后新增）|超节点更新链表只在成功分解结束时清空，不在开始时清空|P5在失败后的下一次分解里死循环，30s时限到后以状态142结束|

**KernelTests与WorldTests在两种后端下**（`math/backend-comparison.log`）：基点`517ffbc`与工作树都在`SWIFT_DETERMINISTIC_HASHING=1`下运行，日志可不加掩码逐行比较；Swift按最短往返形式打印double，行相同即其中每个数逐位相同。基点WorldTests两次运行0行不同。

|套件|基点|accelerate（默认）|portable|
|---|---|---|---|
|KernelTests|59/59|59/59，与基点0行不同|59/59，与基点0行不同|
|WorldTests|26/26|26/26，与基点0行不同|26/26，与基点9行不同|

KernelTests只打印PASS与FAIL名，不打印数值，所以它的「0行不同」只说明通过集合相同。路由对照（`math/routing.log`）：accelerate后端下两套件的portable分解次数都是0，路由失败版也全过；portable后端下KernelTests调用portable分解61次，WorldTests调用1446次（最多的是n=34、352、68），路由失败版KernelTests 17项FAIL，WorldTests的W1报`factorizationFailed`后在W8强制解包处中止。环境变量确实生效，且两套件的稀疏求解都经过所选后端。

portable与基点不同的9行是W8、W13、W14、W15、W17、W18、W19、W23、W26的数值字段，差异都在末几位，所有门照常通过。W8联合Schur夹具（质量2e-9kg、阻力1e-12的病态系统）的Schur相对残差为2.49e-11（基点2.71e-11，S1代码2.17e-10，门限1e-9），与稠密直接解的相对差4.33e-11（基点6.96e-11）。

**不设单线程**（`math/without-single-thread.log`）：去掉WorldTests开头的`VECLIB_MAXIMUM_THREADS=1`、使用默认随机哈希种子，portable两次运行26/26，W1（含「Kernel对自身副本逐位相同」的线程对照）通过，两次日志在掩去W2的三个种子相关字段后0行不同，且与单线程、确定哈希下的portable日志0行不同；accelerate两次都是25/26，W1失败（本次一次报notes子步1有126个粒子不同、最大差1.9e-14，另一次报线程对照不逐位，两次日志因此差1行）。portable后端下逐位门不需要单线程环境变量。

## 真实系统对照

`real-systems/RealSystemMain.swift`用现有资产与271、272的装配方式驱动真实World步：round、treble、notes、donut各一只单球（normal材料态、共享膨胀参考只保留knot距离行、tau=0.04s、dt=1/120s、每帧2子步、阻力按270口径、round与notes质量按270与D2的审计值，treble与donut按round的总质量与乳胶质量比缩放），从地面上方2mm以0.3m/s横向速度落下，重力-9.81m/s²，跑48帧；以及D2(b)的两只round相距20mm、相对1m/s迎面相撞（零重力、阻力按资产），跑20帧，接触后两球合并为一个island，联合系统里有跨球低秩行。在指定帧，harness取提交状态与真实惯性目标装配该帧第一个outer迭代的`GlobalEnergySystem`与pattern（与World的`solveIsland`同一调用），分别用Accelerate（`VECLIB_MAXIMUM_THREADS=1`）与portable求解。结果`real-systems/systems.ndjson`与`real-systems/summary.json`，下表为优化后代码的重跑。

|场景|捕获帧|n|nnz(A)下三角|nnz(L)|Accelerate因子最小存储（double个数）|K0行|低秩行|两解最大相对差|相对残差最大值Accelerate/portable|
|---|---|---|---|---|---|---|---|---|---|
|round单球|1、4、8、16、32、48|648|4468|13808|21059|3301|1到4|7.81e-15|7.3e-13/3.7e-13|
|treble单球|同上|764|5158|12506|19794|3721|1到3|1.10e-14|4.2e-13/2.3e-13|
|notes单球|同上|356|2278|3826|7399|1549|1到6|9.06e-15|2.4e-13/2.0e-13|
|donut单球|同上|970|6703|22147|32791|4957|1到3|7.28e-15|7.3e-13/6.0e-13|
|两只round联合|1、3、4、5、6、8、10、14、20|1296|8936|27616|42101|6602|2到16|2.31e-14|7.1e-13/5.9e-13|

nnz(L)比S1的精确最小度少1%到6%（S1为13968、13238、4066、23007、27936）。「Accelerate因子最小存储」含超节点块内的显式零，不是nnz(L)，只说明两者因子规模同量级。

整步（`real-systems/steps/`，同一二进制按accelerate、portable交替各跑3轮）：五个场景两种后端的帧数、outer总数（317、361、333、341、175）与每帧stop原因完全相同，同后端3轮末态逐位相同，两后端末态最大位置差1.0e-14、2.6e-15、4.4e-16、1.0e-15、5.6e-16m；CPU中位数比portable/Accelerate为0.91、1.16、1.03、0.87、1.06（同后端3轮相差可达40%）。分阶段计时见「计时」一节。

## 动态A/B

`dynamic/run-dynamic-ab.sh`把三个现有runner复制到scratch，打上`dynamic/runner-records.diff`（只给每帧记录加全部顶点位置，给SSF runner另加每帧`clock()`CPU时间，物理代码不动），与工作树的`Kernel.swift`、`World.swift`、`PortableSparseCholesky.swift`编译，每条run按accelerate（`VECLIB_MAXIMUM_THREADS=1`）、portable第1次、portable第2次（都不设`VECLIB_MAXIMUM_THREADS`）顺序各跑一次：

- D2两只round迎面相撞（`world-contact-2026-09-23/two-ball/`，a无阻力、b有阻力，各69帧，分离后再跑60帧）；
- D1直墙推round（`world-contact-2026-09-23/wall-push/`，1.0m/s与0.3m/s，各240帧，推1s后观察1s）；
- 单球Kernel的SSF三态循环（`candidate-tri-state-reference-ssf-2026-09-23/dynamic/`，legacy资产round、treble、donut，270帧：充到normal、保持、充到max、保持、放气、保持，走`Kernel.stepGlobalMaterialExperiment`而非World）。

完整NDJSON留在scratch，`dynamic/analyze-dynamic-ab.py`写`dynamic/dynamic-ab.json`与`dynamic/position-difference.png`。关键统计直接用各runner自己的分析器：`analyze-two-ball.py`与`analyze-wall-push.py`在临时目录里对各臂的副本运行，SSF的`analyze_dynamic.analyse`只读导入。

**复现与存档核对**：accelerate臂的D2与D1结果在去掉计时与新增位置字段后与`world-contact-2026-09-23/`里的存档0条记录不同（70、70、241、241条），说明补丁没有改变物理，且工作树accelerate等于存档所用`cc8d354`。SSF存档用的是`e38e58d`的Kernel且其脚本未设`VECLIB_MAXIMUM_THREADS=1`，271帧中270帧不同，存档保存帧上的位置差为6.0e-14（round）、5.9e-9（treble）、1.0e-13（donut）m，与下面两后端之差同量级，也就是说treble的放大不是portable特有的。

**完整性**（优化后代码，`dynamic/dynamic-ab.json`）：七条run在三个臂下都没有失败stop（stop原因只有converged与completed，SSF另有第0帧的initial），严格穿越与翻转三角形都是0；portable两次的全部记录（去掉计时字段后按最短往返逐字段比较）逐位相同，由此算出的关键统计也逐位相同；accelerate与portable之间没有任何一帧的stop原因、子步stop原因或outer次数不同（D2、D1记录了outer次数，SSF未记录）。

**逐帧位置差**（accelerate对portable第1次，全部顶点的最大距离，图见`dynamic/position-difference.png`）：

|run|第一次非零帧|第10帧|第50帧|第100帧|第200帧|末帧|最大|
|---|---|---|---|---|---|---|---|
|D2 a无阻力|3|4.5e-16|4.1e-15|无|无|8.5e-15|8.5e-15|
|D2 b有阻力|1|3.4e-16|3.4e-15|无|无|6.1e-15|6.1e-15|
|D1 0.3m/s|8|2.2e-16|1.0e-15|4.6e-15|1.7e-14|2.5e-14|2.5e-14|
|D1 1.0m/s|3|1.8e-16|8.7e-16|6.5e-15|1.2e-14|1.9e-14|1.9e-14|
|SSF round|1|1.2e-16|1.4e-15|4.1e-15|3.8e-14|9.3e-14|9.3e-14|
|SSF treble|1|3.9e-16|1.2e-15|9.5e-16|4.9e-9|2.3e-8|2.3e-8|
|SSF donut|1|1.9e-16|1.3e-15|2.9e-15|4.7e-14|1.0e-13|1.0e-13|

单位m，D2只有69帧，物体尺度约0.1m（单球）到0.57m（两球总跨度）。除treble外差异从1e-16量级缓慢增长到1e-14至1e-13，接触期间没有突跳。treble在第174帧（max保持段）从1.7e-14跳到4.2e-9，之后在放气段增长到2.3e-8；S1代码下同一run在第169帧跳到1.7e-9，另在第151帧一次子步stop原因不同（completed对converged）。SSF runner不记录outer次数，推测跳变来自某个子步Newton停止判据在门限附近换边（多或少一次迭代，差即一步增量的量级），未证实；这是舍入级差异被停止判据放大，两种后端都正常收敛，不当作错误。

**关键统计**（accelerate对portable第1次）：

|run|统计|accelerate|portable|相对差|
|---|---|---|---|---|
|D2 a|首次接触、末次接触、分离帧；跨球行峰值|3、8、9；16|3、8、9；16|相同|
|D2 a|质心速度恢复系数|0.13486472701569674|0.13486472701567065|1.9e-13|
|D2 a|接触期最小间隙m|5.6724837426126395e-6|同左|0|
|D2 b|首次接触、末次接触、分离帧；跨球行峰值|3、8、9；16|3、8、9；16|相同|
|D2 b|质心速度恢复系数|0.12635443804233248|0.12635443804232535|5.6e-14|
|D2 b|接触期最小间隙m|5.719213171638579e-6|5.71921317169409e-6|9.7e-12|
|D1 1.0|首次、末次接触帧；接触帧数|3、120；73|3、120；73|相同|
|D1 1.0|质心速度峰值m/s|1.1181933355417428|1.118193335541753|9.1e-15|
|D1 1.0|停墙时质心速度m/s|1.0023930053134285|同左|0|
|D1 1.0|贴墙侧速度最大相对偏离（除各段首帧）|0.0026244222850682064|0.002624422285041561|1.0e-11|
|D1 1.0|末帧能量残差/外功|-0.12384978162175961|-0.12384978162184182|6.6e-13|
|D1 0.3|首次、末次接触帧；接触帧数|8、14；7|8、14；7|相同|
|D1 0.3|质心速度峰值m/s|0.34018588674037875|0.3401858867403761|7.8e-15|
|SSF donut|孔面积比f180/f90|1.7042594703952143|1.704259470395211|2.0e-15|
|SSF donut|f180颈root、upperNeck宽与长mm|17.04035424761149、47.495932388675996|17.040354247611482、47.49593238867606|≤1.3e-15|
|SSF round|f180颈root、upperNeck mm|17.860438143734235、56.97505753049076|17.86043814373421、56.97505753049087|≤2.0e-15|
|SSF round|f0到f270回归RMS mm|0.02420811267148368|0.02420811267021881|5.2e-11|
|SSF treble|孔面积比f180/f90|1.705937289494529|1.7059372893833438|6.5e-11|
|SSF treble|f180颈upperNeck mm|33.89949774111483|33.89949775123208|3.0e-10|
|SSF treble|f180体形相似残差RMS mm|0.05224815374663426|0.05224816597768584|2.3e-7|
|SSF treble|f0到f270回归RMS mm|0.11334006846557614|0.11335366829197448|1.2e-4|

`dynamic-ab.json`的`keyStatisticsComparison`列出每条run全部数值叶子中相对差最大的几项，排在前面的都是本身接近0的量（如f90压力1e-12、线性残差1e-9、动量1e-16），相对差大而绝对差在舍入级。treble的f0到f270回归RMS相对差1.2e-4，对应约1.4e-8m，与第174帧后的位置差一致。

## 计时

全部与另一轨并发。`bench/run-bench.sh`对S1截取的33个真实系统（五个场景、6或9个捕获帧）分阶段计时：Accelerate单线程（`VECLIB_MAXIMUM_THREADS=1`，下称A1）、Accelerate默认线程数（不设，下称AD）、portable（下称P）以及审查后加入的S1代码portable（`cb50d96`的`PortableSparseCholesky.swift`与同一份Kernel和harness编译，下称S1）四个臂各在独立进程里、交替跑3轮，每轮每系统每阶段先热身3次再取31个样本，同一场景的样本合并（186到279个）后取中位与90分位。每个样本是一次调用的墙钟时间（`CLOCK_UPTIME_RAW`）；另记该阶段全部样本期间的进程CPU时间与墙钟之比，大于1说明Accelerate用了多线程。阶段：符号分析（从已装配好的CSC出发的排序与符号分解）、数值分解（Accelerate按Kernel的方式`SparseFactor`加`SparseCleanup`）、一条稠密右端、每条低秩右端（按Kernel的方式解全部低秩行再除以行数）、整次Kernel全局求解（值累加、分解、全部右端、Schur）、Kernel的pattern装配加符号分析。结果`bench/bench.json`与`bench/bench.png`。

**S1与S2同一次运行内的比值**（审查后重跑，`bench/run.log`记录负载从8.25到4.96；四个臂在同一轮里交替：A1、AD、S2代码的portable（下称P）、从`cb50d96`取出S1代码编译的portable（下称S1），`Kernel.swift`、`World.swift`与harness两者相同。每格依次为S1/A1、P/A1（括号内为90分位之比）、P/S1，都是中位数之比）：

|场景|符号分析|数值分解|稠密右端|每条低秩右端|整次Kernel全局求解|
|---|---|---|---|---|---|
|round单球|7.63、2.99（2.76）、0.39|1.35、1.35（1.16）、1.00|1.35、1.36（1.14）、1.01|1.26、1.39（1.20）、1.11|1.16、1.21（1.23）、1.05|
|treble单球|6.78、3.10（3.34）、0.46|1.09、1.05（1.11）、0.97|1.26、1.30（1.39）、1.03|1.29、1.32（1.40）、1.02|1.13、1.08（1.25）、0.95|
|notes单球|4.54、2.80（3.07）、0.62|0.57、0.63（0.75）、1.09|1.13、1.14（1.20）、1.01|1.16、1.14（1.15）、0.98|0.99、0.93（0.89）、0.94|
|donut单球|8.59、2.81（2.69）、0.33|1.44、1.32（1.30）、0.92|1.31、1.27（1.27）、0.97|1.23、1.30（1.28）、1.05|1.23、1.18（1.09）、0.96|
|两只round联合|8.22、2.89（3.10）、0.35|1.44、1.40（1.43）、0.97|1.36、1.35（1.42）、0.99|1.26、1.25（1.47）、0.99|1.32、1.30（1.11）、0.98|

**绝对值**（us，中位/90分位，依次A1、AD、P、S1）：

|场景|符号分析|数值分解|稠密右端|每条低秩右端|整次Kernel全局求解|pattern装配加符号分析|
|---|---|---|---|---|---|---|
|round单球|93/113、98/122、279/313、712/776|81/103、95/112、110/119、110/121|14/18、15/18、19/20、19/21|14/18、15/17、19/21、17/23|239/272、276/315、291/334、278/308|3244/4096、3389/4093、3519/3830、3999/4317|
|treble单球|106/118、105/116、328/393、718/863|81/96、90/104、85/106、88/111|15/16、15/16、20/23、19/24|15/16、15/16、20/23、19/25|243/265、263/291、262/331、275/344|3742/4014、3765/4007、4273/5067、4563/5634|
|notes单球|43/46、51/69、121/141、196/215|31/33、74/94、20/25、18/20|6/6、7/9、7/7、6/7|6/6、7/9、7/7、7/10|99/119、166/207、93/106、98/112|1437/1521、1650/2007、1549/1717、1638/1810|
|donut单球|155/190、151/182、437/510、1335/1448|140/164、107/124、186/214、202/221|23/27、22/25、29/34、30/33|23/27、22/25、29/34、28/36|375/451、341/387、444/491、462/498|5195/6292、4946/5478、5145/5951、6185/6780|
|两只round联合|187/214、186/214、542/665、1537/1794|153/175、112/134、214/251、221/260|27/30、28/32、37/43、37/44|27/30、28/32、34/44、34/42|469/848、459/817、608/941、619/947|6603/7519、6702/7776、7084/8210、8118/9049|

AD的数值分解CPU/墙钟为3.7到5.3，确实多线程，墙钟在donut与两只round上快于A1（107对140us、112对153us），notes上反而慢（74对31us），整次全局求解CPU/墙钟约2.1到2.3；它不能逐位复现（W1），这里只作参照。

**动态run每帧CPU**（`clock()`，SSF除去第0帧，ms，中位/99分位；优化后代码，`dynamic/run.log`记录负载从5.01到3.98）：

|run|A1|P第1次|P第2次|中位比P/A1|
|---|---|---|---|---|
|D2 a|33.52/66.49|34.76/70.47|35.14/67.77|1.04、1.05|
|D2 b|33.44/68.59|34.26/72.96|33.35/66.44|1.02、1.00|
|D1 0.3|15.72/24.59|16.73/23.41|16.34/29.43|1.06、1.04|
|D1 1.0|15.66/33.18|17.71/40.48|17.68/33.69|1.13、1.13|
|SSF round|6.97/12.02|8.06/12.64|8.25/12.87|1.16、1.18|
|SSF treble|12.17/19.84|12.68/24.33|11.80/26.09|1.04、0.97|
|SSF donut|11.96/15.72|12.98/16.36|15.10/22.75|1.09、1.26|

优化前（S1代码，提交`0bee23f`里的`dynamic/run.log`记录负载从7.25到9.97）每帧CPU中位比为0.86到1.79，其中D2 b为1.79、D2 a为0.86，同一后端两次之间也差到28%，并发噪声大于后端差异。

**优化**：S2的第一次计时（S1代码，提交`0bee23f`里的`bench/bench.json`，负载13.71到12.11）里，符号分析为A1的4.7到8.5倍、数值分解在round、donut、两只round上1.6到2.1倍，超过1.5倍的门槛，于是先剖析再做一轮优化。临时剖析（在scratch里对五个真实系统逐阶段计时，数字未入库，不能复核）显示：符号分析里排序占68%到80%，L模式约10%，置换、消去树与后序合计约10%到15%。对应改动三项，都是有文献依据的标准做法：（1）排序换成商图近似最小度（元素吸收、超变量、近似外部度、度桶），nnz(L)少1%到6%；（2）数值分解改为基本超节点左视，稠密更新块按列主序累加后一次散射；（3）四个及以上的右端成块求解，同时删去对本类系统无益的稀疏可达集前代。

**优化的实际效果**（上面同一次运行内的P/S1）：只有符号分析明显变快，P/S1为0.33到0.62，也就是快1.6到3.0倍，pattern装配加符号分析因此快5%到17%。数值分解P/S1为0.92到1.09，稠密右端0.97到1.03，每条低秩右端0.98到1.11，整次Kernel全局求解0.94到1.05，都在同后端重复的噪声之内：在这些系统上超节点数值分解与多右端成块没有可测的收益。审查前的README把优化前后两次不同负载的运行相比，得出数值分解从1.6到2.1倍降到0.57到1.33倍、整次全局求解从约1.25倍降到约1.0倍，这是负载不同造成的，已撤回（见「审查与修复」E1）；P/A1本身随负载变化，跨运行不可比。

**剩余差距**：本次负载8到5下，P/A1超过1.5倍的只有符号分析（2.8到3.1倍，每次pattern重建多约0.08到0.36ms）；数值分解P/A1为0.63到1.40，整次Kernel全局求解0.93到1.30。但独立审查在负载约15、另一次在15.8到10.4下的同一次运行交替对照中，数值分解P/A1在round、donut、两只round上为1.54到1.69或1.32到1.57，有的超过1.5倍。所以数值分解是否低于1.5倍门槛与负载有关，目前未定，须由编排者在空闲机器上用`bench/run-bench.sh`（已含S1臂）重跑后再下结论。符号分析每个step（World为每个island段）只做一次，与outer迭代数无关；同一次重建里Kernel自身用Set与Dictionary装配pattern与slot要1.4到6.4ms，两种后端都付，远大于这部分差距。再往下的可做项是把首次置换加消去树合成一遍、用消去树重标号代替第二次消去树、L模式按列计数一遍填充，本轮未做。

## 审查与修复

S1与S2提交后，独立审查与对抗核验确认了7条问题（1条major、6条minor），逐条处理如下。实现代码的数值路径没有改动（`PortableSparseCholesky.swift`只改类型注释），所以`--dump`的9577行位模式、KernelTests与WorldTests的日志、真实系统对照与动态A/B都与审查前相同（`math/world-portable.log`、`math/kernel-portable.log`、`math/routing.log`重跑后逐字节不变），后两者没有重跑；分阶段计时按E1重跑。

|编号|级别|问题|处理与验证|
|---|---|---|---|
|N1|minor|portable对+inf对角主元返回失败，Accelerate在部分输入上接受，这一差异没有记录|不改代码，在「实现」一节加「与Accelerate的主元差异」一段、P6一行与类型注释写明+inf是有意拒绝，并说明当前Kernel里被非有限梯度掩盖；新增`math/AcceleratePivotProbe.swift`，由`run-math.sh`编译运行、写`math/accelerate-pivot-probe.log`，只作记录不作门。本机结果与核验者不完全一致（两个2x2的+inf主元在本机被Accelerate接受、在核验者的harness上失败），README按「部分输入上接受」表述|
|N2|minor|类型注释仍写数值分解逐列进行，实际是超节点|改写为基本超节点左视、每个前序超节点一次稠密更新块、四个及以上右端成块求解|
|E1|major|优化前后的比值跨两次不同负载的运行相比，得出数值分解与整次求解变快、只剩符号分析超过1.5倍；同负载交替对照下这些收益消失|`bench/run-bench.sh`加入S1臂（从`cb50d96`取出S1实现，与同一份Kernel、World与harness编译），四个臂同一轮交替；`analyze-bench.py`加P/S1比值，图加灰色S1柱。重跑确认核验者的结论：P/S1符号分析0.33到0.62，数值分解0.92到1.09，整次Kernel全局求解0.94到1.05。「计时」一节改写为只有符号分析变快，数值分解与多右端成块没有可测收益；数值分解的1.5倍判定标为与负载有关、未定，待空闲重跑；剖析数字标为未入库|
|E2|minor|AMD超变量的集合比较从未被任何门走到，去掉它（M9）P1到P11全过，真实系统也逐位不变|新增P12：540个种子随机的无结构pattern（五个族），做结构对暴力消元、解对稠密oracle、成块多右端对单解逐位的检查；新增红控R7（M9的diff），在Erdos-Renyi第150个种子处越界trap判红。错误合并仍给出合法置换，结构与数值检查本身看不出，P12靠它引发的越界发现，这一点写在「数学门」一节|
|E3|minor|跨进程逐位只写进日志，依赖哈希种子的排序缺陷能通过所有会变红的门|`run-math.sh`在随机哈希种子下做两进程dump比较，不同时在`math/gate-summary.log`记FAIL并以非零状态退出，不设单线程的两次portable WorldTests不同也一样；静态检查加`hashValue`与`Hasher`；新增红控R8（相同哈希候选按`hashValue`排序），P1到P12单进程全过而两进程dump不同，判红|
|E4|minor|失败后的合同几乎没测：M4存活，M19让P5死循环而`run-math.sh`没有时限|P5在输入slot 0与最后一个主元处各注入一次失败，检查`isFactorized`为false、再次成功后因子与解和重新分析逐位相同；所有测试进程加时限（perl alarm，数学门30s，套件900s），超时与trap计为失败；新增红控R9（M4）与R10（M19），分别以P5的FAIL与30s超时判红|
|E5|minor|优化前动态run的负载写成12到14|改为提交`0bee23f`里`dynamic/run.log`记录的7.25到9.97；12到14属于同一提交的`bench/run.log`（13.71到12.11）|

重跑结果：`math/run-math.sh`最后一行「all gates green and all red controls red」，P1到P12全过，R1到R10全红，两进程dump相同，两后端KernelTests 59/59与WorldTests 26/26且与审查前逐行相同，portable不设单线程两次26/26且逐位相同；分阶段计时见「计时」一节（负载8.25到4.96，与另一轨并发）。审查前提交`8f08258`的提交说明里「数值分解降到0.57到1.33倍、整次Kernel全局求解0.88到1.16倍」的归因以本节和「计时」一节为准撤回。

## 限制

- 全部计时与另一轨并发，负载在4到14之间变化（审查者的对照在10到18之间），同后端重复可差40%，P/A1本身随负载变化，只能比较同一次运行内的比值；数值分解是否低于1.5倍门槛因此未定。空闲时按「复现」一节重跑后才可作定量结论。
- 多右端成块的阈值4只来自一次并发下的实测。
- 跨CPU架构与Windows上的逐位相同未测；代码不显式调用fma，但编译器在其它平台上是否收缩为fma未检查。
- 真实系统只截取每个捕获帧第一个outer迭代的系统；动态A/B只覆盖上述七条run，SSF runner不记录outer次数，treble跳变的成因是推测。
- 分阶段计时用墙钟，动态每帧CPU用`clock()`（多线程时会累加各线程，A1与P都是单线程）。

## 复现

- 数学门、红控、两种后端的KernelTests与WorldTests、路由对照与不设单线程：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/math/run-math.sh`，共21次编译（含10个红控与Accelerate主元探针），与另一轨并发时约7min；最后一行是总判定，脚本退出状态非零即有门不绿或红控不红。
- 真实系统对照与整步计时：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/real-systems/run-real-systems.sh [每个系统计时重复次数，默认15] [每后端整步轮数，默认3]`，并发时约1min。
- 动态A/B：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/dynamic/run-dynamic-ab.sh`，3次编译加21条run，并发时约2.5到3.5min。
- 分阶段计时：`bash data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/bench/run-bench.sh [每阶段每系统样本数，默认31] [轮数，默认3]`，四个臂（含从`cb50d96`取出的S1代码），并发时约3.3min；它读取`dynamic/dynamic-ab.json`里的每帧CPU，所以放在动态A/B之后。
- 编排者空闲时一条命令重跑全部计时（约9min）：`D=data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23; bash $D/real-systems/run-real-systems.sh && bash $D/dynamic/run-dynamic-ab.sh && bash $D/bench/run-bench.sh`
- 单独编译可移植门：`swiftc -swift-version 6 -O -warnings-as-errors PortableSparseCholesky.swift PortableCholeskyTests.swift`（在`behavior-prototype/`下，不加Accelerate）。
