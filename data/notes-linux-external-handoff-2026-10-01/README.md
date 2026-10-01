# Notes Linux外部交接资料索引与只读核验

记录日期：2026-10-01。本目录为`docs/handoff/notes-linux-external-agent-handoff-2026-10-01.md`保留来源索引、提交核验和入口边界。 外部交接文件清单、SHA-256、字节数及排除范围见[`package-manifest.json`](package-manifest.json)；其中登记的已提交源码差异为[`committed-714bf8d-to-5621d86-source-tests-package-resources.patch`](committed-714bf8d-to-5621d86-source-tests-package-resources.patch)，只供按收件方basecommit评估，不自动应用。资料准备阶段只读浏览仓库内容及Git元数据，没有编译、运行测试、跑benchmark或启动App。后续交接归档只读取manifest列出的文件，不清理或覆盖工作树。

## Git与版本证据

- 资料准备时的已提交HEAD：`5621d86ab84daa4de6357b1df440e40b59c2c19a`，分支`codex/v2-c2-g-integration-2026-09-27`。`packaging/Info.plist`在该提交为2.1.0 build17；这不是当前未提交工作树的版本声明。
- 首个将主线包元数据恢复为2.1.0的提交：`714bf8d04bf8d380e200f73e54d29854df7444e1`，父提交`692e786fb9e1421ca3b036cbb9d232cc47b43d20`；Info.plist为2.1.0 build1。commit标题`chore(release): return mainline metadata to v2.1.0`。
- 2.1有界产品岛并行的功能提交：`cd3fedab46f96ce35522527a9b03376cc783a83b`，标题`feat(v2.1): enable bounded product island parallelism`，父提交`1046f02fb1bd7de86bcfef877db4233d4678ce1e`。
- `714bf8d..5621d86`区间的World2源差异摘要：`BoundedIslandExecutor.swift`+220行；`Kernel.swift`+159/-35；`World.swift`+146/-22；`World2FixedScene.swift`+26/-3；`WorldProductReadings.swift`+6/-2。说明基线与当前提交间仍有显著变化，外部agent必须显式申报自己拿到的基线。
- 核验命令：`git rev-parse HEAD`；`git show -s --format='%H%n%P%n%ad%n%s' --date=iso-strict 714bf8d`；`git show 714bf8d:packaging/Info.plist`；`git show 5621d86:packaging/Info.plist`；`git diff --numstat 714bf8d..5621d86 -- Sources/BalloonWorld2`。

## 必读规则与需求决策

- 仓库入口与通用约束：`CLAUDE.md`，特别是§3.1说明`BalloonCore`以无GUI/Linux可测试为目标；这不保证整个Package Linux可构建。
- 长跑、增量日志与测试调度：`docs/development-guide.md`§2.7、§2.8。
- 后续需求顺序和正式验收：`docs/handoff/expanded-backlog-decisions-2026-10-01.md`第1项及Notes局部充盈条目。
- LF3/LF12、Q82形态补充、Q71颈部合同：`docs/requirements-open-questions.md`约406至420行；旧合同与用户补充分别定位在Q82、Q71/Q72/Q74条目。
- 当前路线和正式产品接线差距：`docs/handoff/notes-local-fill-neck-route-2026-10-01.md`及`data/investigations/notes-creep-2026-10-01/q82-q71-production-route.md`。
- 慢移次序、sleep门和探针证据边界：`docs/handoff/notes-creep-plan-2026-10-01.md`、`data/investigations/notes-creep-2026-10-01/README.md`。其中已记录的current-build4 source probe不是Notes交错场景重现，不替代此次交接目标。约8.567秒sleep来自本地离屏合成Notes N1重力加地面探针，不是用户提供的交错场景基线，也不是交错后入睡的记录。可回溯到`data/investigations/notes-creep-2026-10-01/next-baseline-v1/runs/notes-baseline-20261001/RESULTS.md`、`offline-summary-v2.json`、`notes-N1-10s.ndjson`、`notes-N1-30s.ndjson`及对应`notes-N1-10s-run.json`、`notes-N1-30s-run.json`。10秒和30秒请求均在模拟时间8.566666666666501秒、第2056步进入sleep；sleep冻结后续运动状态而world time继续推进。交错场景尚未重现，冻结后的相同轨迹不能证明此前长期平衡。

## 9月27日前后Q82/Q71重点档案

- `data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/README.md`：整体进展与关键失败摘要。
- 同目录`Q82-GATE-PREP.md`：真实World与隔离分配器的区别、短门和LF3三角/顶点delta不可直接互换、入口历史命令与时长估计。
- 同目录`Q82-LOCAL-LEDGER.md`：实验默认关闭、账本定义、短帧数据不能替代完整LF12。
- 同目录`Q82-TRANSPORT-TIME-SCALING.md`：完整真实循环失败、放气第2359段附近`seedTriangleInfeasible`及纯分配长循环边界。既有日志在`math/q82-notes-seed-retry-full-cycle-{progress,xctest}.log`、`math/q82-notes-objective-full-cycle-{progress,xctest}.log`及README引用的相应目录。所有失败原始日志必须保留。
- 同目录`Q71-WORLD2-PORT.md`和同目录主README Q71记录：已有颈部偏好持久化不等于物理映射；与局部充盈的接线和验收尚未完成。
- 2026-10-01整理版：`docs/handoff/notes-local-fill-neck-route-2026-10-01.md`和`data/investigations/notes-creep-2026-10-01/q82-q71-production-route.md`。

## 可移植与不可直接复用的入口

- 纯Swift稀疏Cholesky独立门：`data/investigations/rehaul-2026-09/behavior-prototype/portable-cholesky-2026-09-23/README.md`、当前实现`Sources/BalloonWorld2/PortableSparseCholesky.swift`、历史实现快照`data/investigations/rehaul-2026-09/behavior-prototype/PortableSparseCholesky.swift`及独立测试`data/investigations/rehaul-2026-09/behavior-prototype/PortableCholeskyTests.swift`。历史文档给出独立编译命令，不加Accelerate。命令只覆盖矩阵算法单测，不覆盖Kernel/World或Notes场景；Linux实际运行由外部agent核对toolchain后记实测。
- Q82隔离分配层入口`data/investigations/rehaul-2026-09/behavior-prototype/phase3-p3d2a-2026-09-25/run-gates.sh`显式使用`-framework Accelerate`，所以不是Linux入口；只测纯分配结果也不能证明真实物理网格。
- `Package.swift`声明`.macOS(.v14)`，`BalloonWorld2`链接Accelerate，`BalloonSpace`为App产品目标。不要声称整个包或全部`swift test`可在Linux运行。具体`BalloonCore` target在外部checkout能否单独解析/编译尚未实测。
- 当前真实World的局部充盈测试函数位置：`Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift`中`testExternalNotesDeflatedPhysicalProgressWhenProvided`、`testOptInNotesLocalFillCommitsWithGasAndKeepsDefaultOff`、`testQ82AllocatorCycleLedgerWhenRequested`。本机测试依赖当前Package及Accelerate/Mac生成描述，不能交付未经Linux验证的现成命令。
- Notes慢移探针`data/investigations/notes-creep-2026-10-01/compile_probe.py`读取本机SwiftPM `description.json`并链接Accelerate，依赖Apple环境；不得拷到Linux直接执行或声称便携。
- Notes真实World driver与filter：`Tests/BalloonWorld2Tests/WorldLocalFillIntegrationTests.swift:315`的`testExternalNotesDeflatedPhysicalProgressWhenProvided`；完整物理循环为同文件`testQ82ExternalFullCycleWhenRequested`。两者显式由环境变量选择，后者必须通过`P3LF_Q82_FULL_CYCLE=1`启用并通过`P3LF_Q82_CYCLE_LOG`增量记录。
- 实测过的120段Mac runner命令结构见`data/investigations/rehaul-2026-09/behavior-prototype/phase3-product-integration-2026-09-27/Q82-GATE-PREP.md`「真实notes仪表短门命令」；它依赖`-framework Accelerate`，Linux须在独立manifest中移植目标并将同一test source作为真实World运行入口。

## World Linux移植切入点

- Apple框架导入只在当前`Sources/BalloonWorld2/Kernel.swift`和`Sources/BalloonWorld2/World.swift`发现。`Kernel.swift`除`import Accelerate`外有`SparseOpaqueSymbolicFactorization`存储属性、`SparseFactor` symbolic/numeric调用、`SparseMatrixStructure`、`SparseMatrix_Double`、`DenseMatrix_Double`、`SparseSolve`及资源清理；`SparseBackend.selected`可选择portable，但Accelerate API仍在编译图中。
- `World.swift`除`import Accelerate`外只有`WorldPatternCache.release`对symbolic对象执行`SparseCleanup`。Kernel/World还从Darwin导入`clock()`；Linux需条件导入Glibc或做计时API抽象，不改变物理步长和算术路径。
- 可移植分支需条件隔离Accelerate import、opaque存储类型、symbolic/numeric初始化及cleanup；Linux default backend指定`.portable`，Mac现有Accelerate default与表达式顺序保留。SwiftPM manifest的Accelerate链接设置也要按平台条件化。`BALLOON_PRODUCT_LOCAL_FILL`需保留，否则Q82相关Kernel材料指标字段可能不编译。
- 独立Linux manifest建议只挂Core、MeshKit、World2和World2 XCTest target，不构建AppKit `BalloonSpace`目标。完整正确性目标是现有World2测试加`WorldLocalFillIntegrationTests.swift`中的真实Notes World driver，不是只有PortableSparseCholesky测试。可在agent独立checkout内建立这种入口并运行真实World，不改本机主线；manifest和condition patch随最终patch交付。
- 资产输入：`P3LF_NECK_ASSETS`应指向包含已批准颈部链形态的目录，实际需要`notes.balloonmesh`和匹配的`notes.ssf.json`。当前仓库有`data/notes-current-asset-neck-ssf-plan-2026-10-01/`多个候选以及旧`ssf-q67-2026-09-25`资产；不可仅按文件名猜哪个已批准，agent须依据当下需求决定和认证记录核对版本与SHA。旧9/27命令引用的`.claude/worktrees/v2-neck-chain-2026-09-26`不保证存在于当前Linux checkout。
- 低成本真实World入口变量：`P3LF_NECK_ASSETS=<目录> P3LF_Q82_DIAGNOSTICS=1 P3LF_Q82_DIAGNOSTICS_PIECES=120`配`swift test --filter WorldLocalFillIntegrationTests/testExternalNotesDeflatedPhysicalProgressWhenProvided`；原Mac命令还显式传`--disable-sandbox --jobs 2 --scratch-path`与缓存变量，见Q82-GATE-PREP.md。Linux manifest/toolchain/SwiftPM行为未实测，不宣称命令可原样运行。
- 完整24秒入口：`P3LF_Q82_FULL_CYCLE=1 P3LF_NECK_ASSETS=<目录> P3LF_Q82_CYCLE_SHAPE=notes P3LF_Q82_CYCLE_SUBSTEPS=1 P3LF_Q82_CYCLE_LOG=<新日志>`配`--filter WorldLocalFillIntegrationTests/testQ82ExternalFullCycleWhenRequested`。重复前先看README历史失败和原日志，评估运行预算，日志用新路径；必须保存每段进度和失败。Linux运行结果只能报告在该平台真实观察到的World门，LF3/LF12正式验收仍依据完整门和正确性合同。

实际Linux编译与测试状态：无。本目录记录的是源码静态核验与历史Mac runner证据，不是Linux实测。

## 只读命令记录

本次核验命令均为Git元数据和文本读取：

```text
git status --short --branch
git rev-parse HEAD
git log --oneline --decorate --all --grep='2.1.0' -20
git log --oneline --all --first-parent -30
git show -s --format='%H%n%P%n%ad%n%s' --date=iso-strict 714bf8d
git show 714bf8d:packaging/Info.plist
git show 5621d86:packaging/Info.plist
git diff --numstat 714bf8d..5621d86 -- Sources/BalloonWorld2
sed/rg/find定位本README所列规则、源文件及历史日志
```

未执行任何编译或运行命令。当前工作树在核验时为大量修改/未跟踪状态；本任务写入仅限新建本README及主交接文档。

## 交接传递方式更新

2026-10-01按需求方最新指示停止归档，不再生成或传递压缩包。外部agent已有完整git仓库，交接通过仓库内本文档和manifest登记的来源资料进行。曾生成的tar.xz因成员审计发现额外macOS`._`元数据文件而未通过审计，已移入`__deprecated/notes-linux-handoff-2026-10-01/`保留；按要求不修复、不继续压缩，也不将其作为交付包。生成记录及manifest核验结果保留在`archive-audit.json`。
