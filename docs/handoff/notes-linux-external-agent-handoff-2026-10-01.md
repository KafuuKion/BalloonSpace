# Notes物理问题交给Linux外部性能agent的交接

日期：2026-10-01。本文把两项Notes问题交给有长期攻坚能力的外部agent做算法分析和候选方案，不授权改变已否决的物理或拓扑合同。外部agent只有Linux环境，没有Mac实机；本地性能探索、基准和原生性能采样暂停，性能agent已有独立授权任务。菜单栏问题挂起，不在本交接范围内。

本文代号释义：Q82是Notes局部充盈，Q71是逐只气球的颈部柔软度设置及其后续物理映射，LF3是局部材料参考对齐单腔目标面积的判据，LF12是局部充盈完整循环的能量账本判据。P3-D2a指局部气体区域分配层，P3-D2b指接入真实Kernel/World物理的后续阶段。代码和环境变量名保留原拼写；叙述中均配对应功能含义。

## 接手前先核对Git基线

准备时的已提交HEAD/包元数据为`5621d86ab84daa4de6357b1df440e40b59c2c19a`，对应2.1.0、build17；这不代表当前未提交工作树或后续build状态。`714bf8d04bf8d380e200f73e54d29854df7444e1`是仓库中首次将主线包元数据恢复到2.1.0的提交，父提交为`692e786fb9e1421ca3b036cbb9d232cc47b43d20`，版本build为1；它的提交说明是「chore(release): return mainline metadata to v2.1.0」。2.1产品岛并行的功能提交是`cd3feda...`（完整对象名见证据索引），它在`714bf8d`之前。请外部agent核对自己实际拿到的git log、HEAD和工作树，明确实际基提交；不得假设已经包含`5621d86`。

以`714bf8d`到本机`5621d86`比较，World2生产源至少含岛执行器新增220行、Kernel新增159/删35行、World新增146/删22行、FixedScene新增26/删3行，另有其它生产、测试和文档变化。性能agent不得把本机脏工作树整体当成可安全覆盖的源快照。候选必须说明`basecommit`，提交或提供可审阅patch，并精确列出编译输入、每段原始日志、实际测试结果和所有失败。保留旧失败，不得覆盖或删掉；本机候选集成时机另行安排，Mac构建和实机验收与Linux候选分析分开。

本机在准备本文件时未编译、未跑benchmark、未启动App。当前工作树有未提交改动；不得清理或覆盖。相关命令和只读核验结果在[证据与路径索引](../../data/investigations/notes-linux-external-handoff-2026-10-01/README.md)。

## 问题一：两圆交错后无外力自行慢移

目标现象是Notes左右两个圆形区域交错后，即使没有外力，仍持续缓慢移动；这个2.x交错现象尚未重现。约8.567秒的记录来自本地离屏探针中的合成Notes N1场景，场景设定重力和地面，没有交错两圆。探针请求10秒和30秒轨迹，均在模拟时间8.566666666666501秒、第2056步进入sleep。sleep会冻结后续运动状态，而world time继续推进，因此两条长轨迹的后续相同状态不能证明睡眠前已达长期物理平衡，也不能证明交错后的慢移。详见[本地探针结果](../../data/investigations/notes-creep-2026-10-01/next-baseline-v1/runs/notes-baseline-20261001/RESULTS.md)、[分析JSON](../../data/investigations/notes-creep-2026-10-01/next-baseline-v1/runs/notes-baseline-20261001/offline-summary-v2.json)、[10秒原始轨迹](../../data/investigations/notes-creep-2026-10-01/next-baseline-v1/runs/notes-baseline-20261001/notes-N1-10s.ndjson)和[30秒原始轨迹](../../data/investigations/notes-creep-2026-10-01/next-baseline-v1/runs/notes-baseline-20261001/notes-N1-30s.ndjson)。该探针是离屏合成场景记录，不是原生App复现。

历史1.x资料曾讨论残余内应力，但它不是已证实的2.x根因。当前2.x使用不同World与统一求解路径，根因仍待在真实交错状态下确定。不得把旧1.x推断写成2.x结论。不得加全局死区、强制锁点或调大阻尼来掩盖运动。sleep会把速度置零，sleep发生后的零速度不能用作睡眠前平衡证据。保持原有sleep、停止、能量、64 outer迭代和事务合同，记录运动轨迹、真实位移、动量/角动量、去刚体形变及sleep/blocked原因；可疑力学根因要由可复现的状态和完整证据支持。

产品问题的执行顺序仍是2.1完成后先做Notes慢移最小复现，再进入局部充盈。算法准备、Linux构建入口和候选探索可以现在提前进行，不必等2.1或逐步等待Root批准。既有探针与分析材料在`data/investigations/notes-creep-2026-10-01/`。该探针README记录的compile脚本依赖Mac SwiftPM `description.json`和Accelerate，Linux不能照抄其生成命令；但这不限制外部agent在独立副本新建Linux Package/编译入口、条件编译隔离Apple专用API、运行完整BalloonWorld2正确性门或真实World Notes driver。任何候选结论必须区分纯数学夹具、真实World和原生App三层证据，纯数学夹具不能宣称Notes功能已完成。

## 问题二：Notes局部充盈与颈部物理映射

这是独立的Q82/Q71后续问题。局部充盈实验默认关闭；正式App仍使用均匀气体路径，World2FixedScene没有登记局部区域图，也没有把颈部物理柔软度映射接入局部充盈。覆盖偏好默认值、存档和恢复已经实现，不代表颈部物理映射完成。

要解决的问题是Notes真实物理网格的完整充气、静置、放气循环，以及颈部局部充盈和柔软度到物理的映射。必须保留历史Notes鼓起方向：左气嘴时外形顺序为左头→左杆→左梁→右梁→右杆/右头；右头可先于右杆。旧LF4b「两头始终比所有连接区领先至少0.03」不再否决这条已接受方向；右侧细序接受右头先鼓起、右杆后鼓起。其它速度、右头注入、静置、真实网格和产品画面仍要分别验证，不得把分配器单测外推成产品完成。

关键失败和验收合同必须原样保留：历史真实World完整循环在放气第2359段附近以`seedTriangleInfeasible`拒绝，不能称为已修复；正式LF3面积相对残差门为1e-12，原定义的逐顶点偏移门为`max|δ|≤0.02`。当前World逐三角偏移的对象和面积函数与旧LF3逐顶点定义不同，不能直接宣告正式LF3通过或失败，也不能把0.025临时研发警戒值改写成正式门。LF12要求完整循环账本残差不超过行幅绝对值和的5%、相邻子步细分有收敛证据、事件功循环界、停止输入后动能对照及非负耗散。需记录可见顺序和实际产品画面。第一次拒绝要保留完整拓扑、输入和失败阶段。

应同时核对两个独立路径：真实World局部充盈路径和隔离分配层。隔离分配层历史的完整24秒循环到放气末段可继续提交，但缺少真实物理网格、材料事件功和World状态历史，因此只作流量分配参考。真实World曾有约24秒长循环在放气第2359段失败，不能用后续纯分配器结果覆盖。既有Q82日志中有超5%的账本残差、三角偏移超过临时警戒值和历史失败，须作为反例留档，不挑选短门PASS替代完整循环验收。

颈部合同也保持独立：采用Q71/Q72/Q74既有方向和端态要求，独立时序、平滑腰、很软档颈部先鼓起再平滑推进球身；既有覆盖默认和持久化合同继续成立。还要处理当前局部充盈球禁止普通尺寸替换、局部充盈阻止sleep等集成边界。当前资产和旧资产拓扑不同，旧三角351、顶点394/407不可移植；先为当前或候选资产生成同拓扑metadata并认证。不得修改用户否决的物理/拓扑合同来换取通过。

## 源文件关系和真实Notes入口

`Sources/BalloonCore/`提供SI单位、粒子状态、物理设置、mesh asset、命令和快照等基础类型；`Sources/BalloonMeshKit/`提供mesh管线，均不导入AppKit。`Sources/BalloonWorld2/PortableSparseCholesky.swift`是Foundation-only的确定性稀疏Cholesky实现。`Kernel.swift`负责材料能量、组装和K0/Schur求解，`World.swift`负责气体、接触岛、段事务、重试/拒绝、睡眠和世界能量账本；`WorldGas.swift`负责共享单腔气量；`P3LocalFill.swift`、`P3LFAssetAdapter.swift`及`WorldLocalFill.swift`负责局部区域映射、资产sidecar和World段接线。`World2ProductProbe.swift`含`makeKernel(asset:latexMass:)`，是现有mesh到2.x Kernel的实用构造入口；该probe本身主要检查普通产品映射，不会自动启用Q82。

最直接的真实World Notes driver是`Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift`。其中`fixture(directory:shape:)`读取`notes.balloonmesh`和`notes.ssf.json`，用`P3LFAssetAdapter`构建局部区域图；`testExternalNotesDeflatedPhysicalProgressWhenProvided`构造真实`Kernel`和`World`、注册真实共享腔气体、显式调用`world.enableLocalFill`并逐步执行`world.advanceSegment`。这个driver是真实World，但不是App UI，也不是当前已验收功能。短档最多120段；完整24秒driver是`testQ82ExternalFullCycleWhenRequested`，由`P3LF_Q82_FULL_CYCLE=1`选择，另有shape、子步数、seed retry、objective damping和增量日志环境变量。其历史完整循环长达小时级，首次尝试先检查真实失败日志和预计成本，避免无增量证据地重复长跑。

现有Mac测试runner的精确调用记录在`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/Q82-GATE-PREP.md`。历史120段短档原样命令如下，路径只对当时的Mac worktree有效：

```bash
P3LF_NECK_ASSETS=~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-neck-chain-2026-09-26/data/investigations/rehaul-2026-09/behavior-prototype/neck-chain-7shapes-2026-09-26/assets P3LF_Q82_DIAGNOSTICS=1 P3LF_Q82_DIAGNOSTICS_PIECES=120 CLANG_MODULE_CACHE_PATH=/private/tmp/balloon-q82-gate-prep-clang SWIFTPM_MODULECACHE_OVERRIDE=/private/tmp/balloon-q82-gate-prep-spm swift test --disable-sandbox --jobs 2 --scratch-path /private/tmp/balloon-q82-gate-prep-build --filter WorldLocalFillIntegrationTests/testExternalNotesDeflatedPhysicalProgressWhenProvided
```

文档记录120段真实notes轨迹在Mac上1/1、135.438秒。`P3LF_LONG_TRAJECTORY=1`会选10秒充气、2400段，不等于完整充放气循环。此命令在Apple环境验证过；Linux不能原样照抄或声称已跑。完整循环使用`P3LF_Q82_FULL_CYCLE=1 P3LF_NECK_ASSETS=<已认证资产目录> P3LF_Q82_CYCLE_SHAPE=notes P3LF_Q82_CYCLE_SUBSTEPS=1 P3LF_Q82_CYCLE_LOG=<新建的递增日志路径>`并过滤`WorldLocalFillIntegrationTests/testQ82ExternalFullCycleWhenRequested`；Linux移植后也须先建立独立scratch与输出目录、记录OS/toolchain/source SHA、逐段日志和中断状态。

## 在独立Linux checkout建立完整World正确性入口

外部agent可以并应当探索完整BalloonWorld2在Linux上的正确性验证。初步源码检查显示，`Sources/BalloonCore/`和`Sources/BalloonMeshKit/`没有Apple专用框架导入；`Sources/BalloonWorld2/`除`Kernel.swift`与`World.swift`外也未发现Accelerate/AppKit/Metal导入，`BoundedIslandExecutor.swift`使用Foundation与Dispatch。全World路径的主要移植面明确集中在两份源文件、package manifest和缓存清理点，可先做最小条件隔离patch，不能因目前`swift test`不确定而停留在纯静态分析。

`Kernel.swift`的Apple专用调用位于：文件顶部`import Accelerate`；`GlobalSparsePattern.symbolicFactorization: SparseOpaqueSymbolicFactorization?`；`Kernel.step`的`SparseCleanup`；`makeGlobalSparsePattern`内`SparseAttributes_t`、`SparseMatrixStructure`与symbolic `SparseFactor`分支；`solveSparsePositiveDefinite`内numeric `SparseFactor`、`SparseMatrix_Double`、`DenseMatrix_Double`、`SparseSolve`、factor `SparseCleanup`。Kernel已有`SparseBackend`以及`BALLOON_SPARSE_BACKEND=accelerate|portable`的数值后端分支，但Linux依然编不过，因为Accelerate类型在源码的import、存储属性、初始化器和分支都属于编译期依赖。`World.swift`顶部也导入Accelerate，`WorldPatternCache.release`调用`SparseCleanup`。要隔离的不是数值算法，而是Apple后端声明和调用。

可评估的Linux隔离方式：用`#if canImport(Accelerate)`包住两个import、Accelerate opaque property/initializer字段、symbolic与numeric分支及cleanup；无Accelerate构建中只编译portable pattern/factorization路径，并将`.selected`缺省固定为`.portable`，显式请求accelerate时给清楚错误。用`#if canImport(Darwin)`/`#if canImport(Glibc)`或跨平台计时抽象替换`clock()`所需C库import，避免改变物理时间步或浮点计算。`Package.swift`把`.linkedFramework("Accelerate")`按manifest运行平台条件加入；不要改用户物理合同或默认Mac的Accelerate基线。所有保护都必须让Mac Accelerate分支保持原表达式和运算次序。

建议在独立Linux checkout或独立portable-package目录建立manifest，只含`BalloonCore`、`BalloonMeshKit`、`BalloonWorld2`和World2 XCTest target，定义原本正式Package使用的`BALLOON_PRODUCT_LOCAL_FILL`，避免编译AppKit产品target。首先仅跑`PortableSparseCholeskyTests`和两后端既有`KernelTests`/`WorldTests`的portable可适用集合；进一步把`WorldLocalFillIntegrationTests.swift`作为单独test source加入该manifest，显式提供已核对的Notes mesh+SSF目录，再跑上面的120段真实World短档与账本/拒绝回滚短门。不要把Linux隔离manifest当正式产品Package替换，不要删测试来绕过编译失败；每个排除的测试都记录原因。实际Swift版本、manifest行为和是否还需要额外系统库，以Linux运行结果为准。本机本轮没有编译、未测试，不能声称这些步骤已在Linux成功。

隔离后要做差异对照：同一源码和数据在portable后端的既有Mac输出与Linux输出比较正确性门、提交段数、拓扑/失败原因和账本量；任何跨平台浮点分歧单列诊断，不通过放宽容差或改模型掩盖。候选可以独立修改、运行和长时间攻坚，产出一个独立patch供Mac接回核对。Q82完整循环的最终LF3/LF12、产品画面与颈部体验仍必须由适当完整证据确认，Linux World通过本身不能替代Mac可见顺序目检。

可移植稀疏Cholesky单独门仍可作为先手快速确认，源文件`Sources/BalloonWorld2/PortableSparseCholesky.swift`，历史独立test源码为`data/investigations/rehaul-2026-09/behavior-prototype/PortableCholeskyTests.swift`，其已记录的单独编译形式为`swiftc -swift-version 6 -O -warnings-as-errors PortableSparseCholesky.swift PortableCholeskyTests.swift`，不链接Accelerate。它只是全World路线的第一层，不能替代`Kernel`、`World`或Notes driver正确性证据。

## 外部交付格式与集成界线

每个候选交付：1) 实际`basecommit`及本地HEAD；2) 可直接审阅和应用的patch或提交；3) 完整、精确的Swift源文件、宏、资源和命令行编译输入；4) 逐段原始日志及输出文件；5) toolchain/OS、起止时间、实际测试命令、退出码和结果；6) 所有失败与未完成门；7) 候选与基线的差异及是否逐位相同；8) 明确写出Linux能证明什么、Mac实机仍需核验什么。不得只给摘要、截图或PASS字样。不得改动本机主线，不得直接合并或宣称发行通过。候选由主agent在性能探索暂停解除后择时集成，之后分开执行Mac可移植/Accelerate对照、真实Notes World验收和Mac App可见顺序目检。

本交接不处理菜单栏问题。本Notes正确性工作与性能agent已有的benchmark/性能算法任务分开记录、分开判定；可继续其原有性能任务，但不能混跑后把性能变化当成物理正确性证据。Root不在本地启动性能工作。物理候选不得借改合同或隐藏失败状态取得表面通过。

## 给外部agent的首轮任务

首轮直接做：核对Linux checkout真实HEAD与`714bf8d`基线差异；阅读本交接和列出的Q82/Q71资料；创建独立Linux编译manifest/条件隔离patch；复用`PortableSparseCholeskyTests.swift`确认稀疏后端门；将完整`Sources/BalloonWorld2`、Core/MeshKit依赖和World2测试纳入Linux正确性入口；找到本分支实际可用且通过资产认证的Notes mesh与SSF文件，记录SHA；运行一个低成本真实World Notes段级driver作为接线烟雾门，再运行120段notes慢档和局部充盈短门；将每个阶段日志、命令、退出码和差异写入agent自己的handoff目录。一次失败后保存原始失败并诊断，不调大阻尼、不加全局死区、不改拓扑/数学合同。性能任务保持独立lane，可以按agent既有调度继续，不和Notes correctness runner竞争测量窗口。

候选完成后按basecommit交付独立patch；报告Linux真实World correctness覆盖及未覆盖项，然后由主agent决定接回时机。算法候选与数据/理论准备可先于2.1完成；Notes慢移真实产品复现仍按既定顺序，Notes局部充盈完整产品整合仍排在其后。

以下startup段可直接交给外部agent：

```text
请在你自己的Linux checkout中攻坚BalloonSpace Notes物理问题，先报告OS、Swift版本、git HEAD、工作树状态，以及相对2.1.0 build1基线714bf8d04bf8d380e200f73e54d29854df7444e1所含的提交。先读CLAUDE.md、docs/development-guide.md §3.1/§2.7/§2.8、docs/handoff/expanded-backlog-decisions-2026-10-01.md、docs/handoff/notes-creep-plan-2026-10-01.md、docs/handoff/notes-local-fill-neck-route-2026-10-01.md和docs/handoff/notes-linux-external-agent-handoff-2026-10-01.md。你可以现在开始算法准备、候选实现和Linux正确性入口，不必等待2.1发布或每一步另批；候选只在你自己的独立checkout，最后给出独立patch供Mac接回。

首轮建立完整BalloonWorld2 Linux正确性入口，不止做纯Cholesky夹具。沿PortableSparseCholesky.swift→Kernel.swift→World.swift→WorldLocalFill.swift/P3LocalFill.swift/P3LFAssetAdapter.swift→Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift，隔离Accelerate编译依赖而保留portable算法、数学、拓扑、拒绝回滚、能量和段事务合同。优先复用testExternalNotesDeflatedPhysicalProgressWhenProvided的120段真实World短档，并保留其完整失败日志；用你实际持有且认证通过的Notes .balloonmesh与.ssf.json，记录SHA。之后再评估testQ82ExternalFullCycleWhenRequested的完整24秒循环及成本，禁止把隔离分配器、合成数学夹具或Kernel单测称为World/Notes功能完成。

Notes交错后无外力慢移和局部充盈/颈部映射是两项独立问题。本地合成Notes N1重力加地面探针的10秒和30秒记录在模拟时间8.566666666666501秒、第2056步进入sleep；sleep冻结其后运动状态而world time继续推进。该记录未发生两圆交错，不能当成交错场景重现或长期平衡证据。旧1.x残余内应力不是已证实的2.x根因。不得以全局死区、加阻尼或锁点掩盖问题。Q82保持默认关闭，保留放气第2359段附近seedTriangleInfeasible历史失败；保留LF3正式面积/偏移定义和LF12完整循环账本门、子步收敛、事件功/耗散、停止输入动能对照及用户接受的可见顺序。不得改已否决的物理或拓扑合同。

算法和Linux测试可以提前推进；产品执行顺序仍为2.1完成后先做Notes慢移最小真实复现，再推进局部充盈完整循环和颈部物理接线。你的已有性能benchmark任务与本正确性任务分开记录、分开判定，可依原任务继续；本机Root不启动性能跑数。Linux成功不代替Mac Accelerate对照、Mac原生App目检或用户体验验收。交付basecommit、patch、准确编译输入和manifest、逐段原始日志、OS/toolchain、准确命令/退出码、实际测试结果、失败保留和Linux/Mac证据边界。不得只交PASS摘要。
```
