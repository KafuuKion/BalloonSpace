# 同步材料能量前三帧阶段计时

日期：2026-09-21

标识：`codex/v2-global-energy-cholesky-profile`

基线：Kernel提交`d09754f`，真实输入与probe提交`5954d7b`一致。此次只测共同X、无ground的round与treble各前3帧。正式`Kernel.swift`行为未改；`Kernel-timing.patch`和`ProbeMain-timing.patch`仅在scratch副本中为每个外层聚合阶段CPU时间，没有逐行打印。

## 命令

编译：

```bash
cd /private/tmp/balloon-v2-startup && mkdir -p /private/tmp/balloon-v2-global-profile/module-cache && swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate -module-cache-path /private/tmp/balloon-v2-global-profile/module-cache /private/tmp/balloon-v2-global-profile/Kernel.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/AssetAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/Metrics.swift data/investigations/rehaul-2026-09/behavior-prototype/probe/ProbeOutput.swift data/investigations/rehaul-2026-09/behavior-prototype/candidate-local-inflation/CandidateLocalInflationAdapter.swift data/investigations/rehaul-2026-09/behavior-prototype/candidate-shared-inflation-reference/SharedInflationAdapter.swift /private/tmp/balloon-v2-global-profile/ProfileProbeMain.swift -o /private/tmp/balloon-v2-global-profile/profile-probe
```

唯一一次真实测量：

```bash
cd /private/tmp/balloon-v2-startup && /private/tmp/balloon-v2-global-profile/profile-probe --assets /private/tmp/balloon-v2-startup/Resources/meshes --output /private/tmp/balloon-v2-global-profile/results.json --commit d09754f
```

原始输出为`results.json`，汇总为`aggregate.json`。

## 结果

round共34条外层记录，3帧墙钟合计64.12ms；treble共37条外层记录，3帧墙钟合计58.60ms。两者仍均为3帧converged、nil failure、0交叉、0反向，说明计时副本没有改变已观察行为。`clock()`记录进程CPU时间；Accelerate内部可并行，因此累计外层CPU时间143.86ms高于总墙钟122.73ms，阶段占比应以CPU时间为分母，不能把它与墙钟直接相加比较。

round与treble合计阶段CPU时间：

| 阶段 | CPU时间 | 外层CPU占比 |
|---|---:|---:|
| 材料row、能量与gradient装配 | 7.483ms | 5.20% |
| `JᵀWJ`数值累加、字典、排序及CSC数组构造 | 69.407ms | 48.25% |
| `SparseFactor` | 52.034ms | 36.17% |
| `SparseSolve` | 1.758ms | 1.22% |
| 全体材料三角正向上限 | 3.832ms | 2.66% |
| 线搜试点总能量重算 | 7.586ms | 5.27% |

列出阶段合计占外层CPU的98.78%，其余约1.22%为向量转换、残差计算、诊断构造和计时调用。最大相对线性残差为round`5.61e-14`、treble`2.58e-13`，直接求解精度不是当前耗时或行为失败来源。

## 归因与下一步边界

当前最大单项是每个外层重复构造稀疏数值字典、排序并生成CSC，占48.25%；`SparseFactor`次之，占36.17%；实际`SparseSolve`仅占1.22%。因此下一项有依据的优化是缓存固定自由DOF映射、下三角CSC结构及每个row外积项对应的数值槽位，并复用Accelerate符号分解；每个外层仍须重算`JᵀWJ`数值和执行数值分解。

这里的`SparseFactor`计时调用同时包含符号分析与数值分解，本次没有把两者拆开，因此不能把36.17%直接表述为「纯数值分解」耗时。

这项缓存不能声称解决全部性能：即使完全消除本次归入「稀疏装配」的69.407ms，`SparseFactor`仍占36.17%，且69.407ms中包含不可省略的数值累加，实际收益必然小于48.25%。是否达到产品帧预算必须在缓存实现后用相同输入复测，不能从本次占比直接推算。

本次没有测试20/60/200球、ground、完整8场景或drag，也没有改变材料、预算、目标和求解顺序。结果只定位当前真实前三帧单球求解的阶段耗时。
