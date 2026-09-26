# Q65过载时可选削减求解迭代：2.x World接口

2026-09-26，原独立分支`codex/v2-q65-iteration-option-2026-09-26`基于main`096ccb8`实现；集成分支`codex/v2-integ-q65-iteration-2026-09-26`移植到main`f3dbea8`，纳入P3-D3与App设置集成后的源码。本批只接入2.x data原型的配置与运行时切换，未接产品设置菜单或性能警报器。与1.x的差异：2.x可在性能警报期间以较宽的Newton位移收敛容差提前结束求解；1.x没有该2.x接口。

## 需求与取值

- `docs/requirements-open-questions.md`的Q65要求第三项成为可选设置，默认关闭，设置说明注明恢复系数可能升高20%至47%并出现未计入的能量增益。Q77裁决17接受按「放宽收敛容差」实施。此副作用数字来自P-STRUCT的**outer预算4或3、未收敛照常提交**原型，不能直接当作本实现的实测效果。本实现仍只提交收敛段，实际回弹、能量与性能需在产品集成后单独验证。
- `docs/handoff/claude-v2-progress-2026-09-23.md`编排者裁决17给出1e-7m放宽至1e-6m，P-STRUCT的3只与5只多球指令比约0.87。P-STRUCT证据在`perf-struct-2026-09-24/README.md`第187、204、231、271行；该测量基于旧预算语义与指定6个场景，不能外推为本分支收益。

## 接口与边界

- `WorldConfiguration.reduceSolverIterationsWhenOverloaded`默认`false`。产品可在运行时调用`World.setReduceSolverIterationsWhenOverloaded(_:)`更新设置，性能警报器用`World.setOverloaded(_:)`更新实际过载状态。只有两者都为`true`时位移修正停止门才取1e-6m，否则沿用`Kernel.globalMaterialCorrectionTolerance`的1e-7m。调用约定是在两个`step`之间，避免一帧内改变门槛。
- 摩擦滑移门`1e-3·v_eps·h`、线搜索、三角可行、CCD、outer上限64、失败拆分与只提交收敛段保持原合同。收敛诊断`q`及失败岛的`q`用当前位移容差作为分母，方便解释过载态。默认关闭时同一路径仍取原常量。
- 需要产品接入时，把「过载时削减求解迭代」设置和性能警报状态一起送入上述接口。设置说明必须交代恢复系数与能量风险，并避免把P-STRUCT旧原型的20%至47%当作本实现的测量结果。2.x World尚未替换1.x App引擎，因此本分支没有可操作的产品菜单。

## 短门与待验

- `bash data/investigations/rehaul-2026-09/behavior-prototype/q65-overload-iterations-2026-09-26/run-short.sh`：单帧round夹具验证默认关闭；仅警报或仅设置时，与基线状态逐位相同；同时开启时首个Newton方向不变、诊断位移分母从1e-7m变成1e-6m；四种运行都只提交收敛段。脚本使用绝对源文件路径，确保WorldTests里的`#filePath`正确定位资产。
- 2026-09-26短门结果：portable和Accelerate各1/1通过，原始输出在`short-portable.log`、`short-accelerate.log`。首个Newton位移修正约1.1782e-7m，正常`q≈1.1782`、过载削减态`q≈0.1178`；该夹具从2次outer减为1次。两后端结果一致到浮点舍入量级。此处只验证一个单球单帧夹具的接线，不声称多球约13%收益或回弹量已过门。
- 集成分支在main`f3dbea8`之上以Swift6、`-warnings-as-errors`分别编译并运行portable和Accelerate短门，各1/1通过。移植后重生342份红控补丁并逐份只读运行`patch --dry-run --fuzz=0 -p1`，342/342可应用；重生仅说明变异可安装，尚未验证各击杀门。重生脚本的RN3手工规则随当前`correctionTolerance`变量更新，原RA11、RA21和RN6的上下文也重新锚定。完整红控与长时序仍等需求方通知。
- 合入main`42b767a`后，保留按合并源码编译的两个测试程序并重放同一单帧门，portable与Accelerate均为1/1；原始输出分别见`short-integrated-portable.log`与`short-integrated-accelerate.log`。该重放只覆盖单帧门。
- 长测试按需求方指示暂缓：合入产品与其它批次后，在同一commit上跑两后端全部WorldTests及登记的相关红控；另做多球性能、恢复系数和能量账本的过载开关前后测量。不能用旧P-STRUCT的0.87比和旧预算模式的20%至47%替代这些新测量。
