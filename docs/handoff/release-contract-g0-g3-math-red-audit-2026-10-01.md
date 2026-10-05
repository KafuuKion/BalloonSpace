# 2.1发布合同G0/G3与数学red适用性核对

日期：2026-10-01。范围是只读静态比对合同、运行记录、源码快照、登记表、red runner与现有回归记录。未运行构建、测试、red、预检或App，也未修改源码、登记表、镜像或运行记录。

## 结论

现行G0/G3的数学red重用条件仍然有效，但不能把29b328d的336/337合并结果直接宣称为当前生产源码的完整数学red通过。当前生产`Sources/BalloonWorld2/Kernel.swift`、`PortableSparseCholesky.swift`和`World.swift`与当时red输入不同；当中数学精度及性能修复已改变数学源。当前生产快照脚本会明确报出这3个文件不一致。red runner运行的是历史behavior-prototype目录中的独立源文件副本，不会从`Sources/BalloonWorld2`自动生成或同步13个独立编译输入。

合同要求只要8个数学镜像源或登记SHA变化，就重新评估并运行受影响数学门。该约定没有被新等价测试取代。现有定向等价测试能支持修复范围内的特定数学/几何行为，但不能代替针对新数学源的red重锚，也不能证明337个登记控制当前仍有相同杀伤力。

## 证据与当前范围

合同在[docs/handoff/v2.1-release-scope-2026-09-30.md:13,21,24](v2.1-release-scope-2026-09-30.md:13)规定：8个数学镜像源及登记SHA未变才可复用2.0 red；G0和G3都要求对镜像源或登记SHA变化重新评估相关数学门，red通过不替代产品默认值、IPC诊断或完整帧接线验收。

8个镜像文件由[scripts/dev/check-world2-snapshot.sh:5-8](../../scripts/dev/check-world2-snapshot.sh:5)逐字节比较behavior-prototype与`Sources/BalloonWorld2`：`Kernel.swift`、`PortableSparseCholesky.swift`、`P3ContactMath.swift`、`P3GasMediumMath.swift`、`WorldGas.swift`、`World.swift`、`BoundedIslandExecutor.swift`、`P3RetreatController.swift`。该脚本只比较文件，不生成或同步文件，也不判断red登记项是否仍有效。当前已记录的生产源码SHA见[release-source-hashes.tsv](../../data/investigations/release-contract-g0-g3-math-red-2026-10-01/release-source-hashes.tsv)：3个源不一致，其余5个相同。

历史运行证据是`data/investigations/island-parallel-2026-09-30/full-fast-20260930-29b328d/metadata.json`：commit为29b328d，注册表SHA为`101846ecc1e44c9f4c67d9fb658a5434114c1c0a1ea7cd60248902a4e631c2c6`，选择337项；合并结果是336/337，RA21为`no-kill:HD2`，不是337项全通过。原始运行335项成功，RC24单项修正后另行成功，再合并计数。它证明的是旧基线输入及旧数学源条件下的历史结果。

当前registry文件位于`data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math/red-registry.tsv`。red runner定义于同目录`phase3-red-acceleration-2026-09-26/math/red_runner.py:27-64`，输入组合为CORE4、optional2、EXTRA7，共13个编译源。历史运行metadata的13个SHA包含`P3RetreatController.swift`。runner从behavior-prototype读取独立源文件，并按差异补丁隔离变异，不读取生产源码树。当前`World.swift` prototype相较29b328d历史输入又多14行；因此当前prototype本身也不等同历史red输入。

`scripts/dev/preflight-world2-red-patches.py`只把登记补丁对冻结的prototype文件做`patch --dry-run`，不能证明源码语义覆盖或生产树一致。运行它会创建临时副本并写输出文件，本次按只读边界未执行。它把无补丁的登记项报告为missing diff，不能把该结果解读为变异通过或失败。

## 源码变化与受影响范围

`git diff 29b328d..1046f02 -- Sources/BalloonWorld2/Kernel.swift Sources/BalloonWorld2/PortableSparseCholesky.swift Sources/BalloonWorld2/World.swift`确认修改仅涉及这3个数学源。修改提交为740d572、de011ac、1046f02。对登记补丁旧源码行范围与该提交区间变更行范围做静态重叠筛查，发现直接重叠为Kernel中的RB9、RB35、RB49，以及World中的R19、R86；邻近边界、需人工复核的是Kernel的RB5、RB47和World的R108、RN5、RN8。PortableSparseCholesky登记项没有直接目标补丁。该筛查仅找文本行范围重叠，不证明其它变异不受函数语义、调用关系或输入域变化影响。

已按当前生产8个镜像源码创建隔离freeze。使用旧diff的首次patch-only摘要曾为334/337可落地、R27/R78/R83落点不匹配；首次summary/TSV已被后续after-reanchor结果覆盖，不把重算伪称为原始输出。主执行者已将三项在隔离registry重锚。当前隔离registry的patch-only复查为337/337有diff控制全部可落地，RZ1-RZ4仍缺diff。过程、结果、失败旧补丁全文与复算标注见[data/investigations/red-current-2026-10-01/README.md](../../data/investigations/red-current-2026-10-01/README.md)。dry-run只证明补丁可落地，不证明red门能命中。主执行者已开始当前production freeze的pilot编译，之后按现有并发约束执行数学red；RA21旧结果仍需单独审查是否保留、修正或退役。不要以旧整文件SHA相同、登记表SHA相同或旧red单项数量推断当前源码有效性。

## 新增等价门的证明范围

- `data/investigations/startup-2026-09-30/solver-fix-regression/local-curvature-precision/README.md`记录局部曲率Schur折叠的浮点保护以及5个边界测试，支持高曲率、无效曲率、重复自由度、乱序支撑和相反力等被列场景。
- `.../allocation-cost/README.md`记录对2000组确定性几何输入和边界输入与冻结旧实现按bitPattern比较，支持被测局部几何计算的逐位等价。
- `.../full-gradient-render/README.md`记录力平衡、KKT、摩擦方向梯度、接触行回读及几何渲染路径的定向测试。
- `.../2.1-product/README.md`记录两个产品帧场景对配置、自动归档恢复与场景重建的比对。

这些门支持各自列出的具体行为和输入集。它们不能证明全部动态状态、全部登记变异、历史红控的当前杀伤力、真实并行lane占用或应用帧率；更不能把老red输入SHA搬到新数学源码上继续声称完全适用。

## 建议的下一次最小前检

当前freeze的原始hash及source列表已归档。后续按现行资源与错峰规则执行，无需另行等待资源预算批准：主执行者先完成R27/R78/R83重锚并在隔离试验登记表上做patch预检，再以`--prototype`指向当前freeze、`--registry`指向隔离登记副本运行数学red。命令及fixture解析说明见[前检README](../../data/investigations/red-current-2026-10-01/README.md)。不要把历史prototype预检当生产源码预检。

## 来源数据

本次核对使用的合同、脚本、历史red metadata、登记表、提交差异和等价门记录已列于[源文件与源码哈希表](../../data/investigations/release-contract-g0-g3-math-red-2026-10-01/README.md)。
