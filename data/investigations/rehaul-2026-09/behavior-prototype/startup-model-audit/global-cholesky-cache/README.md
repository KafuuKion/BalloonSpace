# 单次调用内稀疏结构与符号分解缓存

日期：2026-09-21

标识：`codex/v2-global-energy-cholesky-cache`

基线为`d09754f`及probe真实输入提交`5954d7b`。优化只在单次`stepGlobalMaterialExperiment`调用内缓存自由DOF映射、固定下三角CSC连接、每个材料row外积项对应的数值槽位和Accelerate符号分解。每个外层仍重新计算材料row、gradient、`JᵀWJ`数值并执行数值分解。调用结束即`SparseCleanup`符号句柄，Kernel不跨帧保存原生资源。

tension-only边无论当前是否激活都占一个固定pattern索引；inactive边不写数值，但仍推进索引，后续knot、shape和area row不会错用槽位。新增回归使用「第一条膜边受压inactive，第二条knot激活」的解析夹具。临时错误实现让inactive边不推进索引，测试真实变为26通过、1失败；正确实现为27通过、0失败，证据见`../../kernel/global-sparse-cache-red-green.log`。

## 真实数值比较

未优化原始结果为`baseline-results.json`，优化结果为`optimized-results.json`。`compare.py`逐浮点值比较两者，输出`comparison.json`。round与treble均保持3帧converged、0交叉、0反向，outer条数和stop/failure完全相同。最大差异如下：

| 项目 | round | treble |
|---|---:|---:|
| 任一位置坐标 | 0m | 0m |
| 面积残差 | 0m² | 0m² |
| 接受比例 | 0 | 0 |
| `Phi`前后值 | `3.524e-19` | `3.253e-19` |
| 相对线性残差 | `8.181e-15` | `1.016e-13` |

位置、面积和接受决策逐值相同；能量与线性残差差异属于稀疏符号结构及数值运算顺序带来的舍入量级变化，不需要重跑并行中的10场景。

## 同一3帧成本复测

编译仍使用probe的同一真实入口，只把Kernel路径指向优化工作树。唯一一次优化后运行命令：

```bash
cd /private/tmp/balloon-v2-startup && /private/tmp/balloon-v2-global-opt-run/probe --assets /private/tmp/balloon-v2-startup/Resources/meshes --output /private/tmp/balloon-v2-global-opt-run/results.json --commit optimized-working-tree
```

| 形状 | 未优化3帧墙钟 | 优化3帧墙钟 | 未优化outer CPU | 优化outer CPU |
|---|---:|---:|---:|---:|
| round | 55.45ms | 62.09ms | 68.58ms | 35.18ms |
| treble | 58.48ms | 46.55ms | 69.87ms | 34.75ms |
| 合计 | 113.93ms | 108.64ms | 138.45ms | 69.93ms |

外层CPU合计下降49.49%。单次短运行的墙钟合计只下降4.64%，且round墙钟反向增加，说明进程启动、系统调度和Accelerate并行噪声对3帧墙钟影响明显。本次不重复运行取均值，因为任务限定同一3帧只复测一次。能够确认的是缓存显著减少了求解线程消耗；不能从这一次墙钟结果声称帧耗时稳定减半。

本次没有改变材料、8外层预算、共同X、正向可行步、线搜或停止判据，也没有扩测额外负载。
