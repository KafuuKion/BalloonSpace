# 动态接触稀疏结构单次step复用

日期：2026-09-21

标识：`dynamic-contact-pattern-cache-ab`

基线算法：`13a9f4967327dbb721238a37a86a98b1e5be3682`

改动：同一次`stepGlobalMaterialExperiment`内直接比较完整的激活接触row DOF连接列表。列表不变时复用CSC结构与Accelerate符号分解；列表变化时清理旧native句柄并重建。缓存不跨调用或帧保存，也不构造所有vertex-edge组合的稠密超集。数值矩阵仍在每个outer重新装配并做数值分解，材料、接触能量、CCD、线搜与停止规则未改。

## 单测红绿

新增计数但保持旧行为「每个outer都重建」时，`global self-contact CCD`因复用次数为0真实失败，结果38通过、1失败，共39项。随后增加独立活动集合退出夹具；完成缓存后40通过、0失败。

另一临时负向控制在第一次构造后无条件复用旧pattern，忽略后续DOF连接变化。活动接触进入或退出后，debug测试真实触发`Fatal error: Index out of range`；这证明只缓存一次会让新row读取旧槽位。完成版用完整连接列表比较后，同一40项全部通过。

绿命令：`cd /private/tmp/balloon-v2-kernel/data/investigations/rehaul-2026-09/behavior-prototype && swiftc -swift-version 6 -O -warnings-as-errors -module-cache-path /private/tmp/balloon-v2-dynamic-cache-green2-cache Kernel.swift KernelTests.swift -framework Accelerate -o /private/tmp/balloon-v2-dynamic-cache-green2-tests && /private/tmp/balloon-v2-dynamic-cache-green2-tests`

## 真实前三帧A/B

输入、编译方式与`../self-contact-profile/results.json`一致：共同X、`.sharedCavity`、`.barrier`，round与treble各从deflated运行fill首3帧。基线直接复用先前已经保存的单次profile结果；优化版只新运行一次。运行时存在并行agent负载，wall不是安静机器benchmark，process CPU用于主要归因。

|口径|优化前|优化后|变化|
|---|---:|---:|---:|
|6帧process CPU|175.236ms|82.241ms|-53.07%|
|6帧wall|154.627ms|61.694ms|-60.10%|
|pattern+symbolic CPU|113.424ms|16.646ms|-85.32%|
|数值装配+factor/solve CPU|34.900ms|38.101ms|+9.17%|
|接触枚举CPU|3.326ms|3.464ms|+4.15%|
|CCD CPU|3.945ms|4.110ms|+4.18%|
|trial精确能量CPU|8.049ms|8.684ms|+7.89%|

非目标分项的小幅上升与本次并行负载和单次测量波动一致，本轮没有据此调整任何其他代码。目标分项`pattern+symbolic`减少96.778ms，并解释总CPU的主要下降。

优化后6帧合计重建8次、复用59次。逐帧重建/复用为round：1/11、1/10、1/10；treble：1/9、3/10、1/9。treble第2帧接触连接确实变化，因此完成版没有错误地固定首次pattern。

A/B全部6帧的stop reason、failure、真实交叉数和反向三角数一致：均`converged`、`failure=nil`、0交叉、0反向。最大单粒子位置差为6.00445e-16m，最大净面积绝对差为1.11022e-16m²，属于浮点舍入量级。两版均持续增加净面积。

## 文件

- `results-after.json`：优化版完整位置、状态、分项计时和逐帧重建/复用次数。
- `comparison.json`：逐帧A/B误差及合计分项。
- `run-after.log`：优化版程序标准输出。
- `timing.patch`：只用于本次测量的临时计时改动；正式Kernel没有加入分项计时开关。
- 优化前原始结果保留在`../self-contact-profile/results.json`，未复制或覆盖。

## 独立问题边界

本提交不处理径向release f51。round的局部材料塌缩和treble静态几何近距离误判已有独立证据，不能由本次性能缓存的通过结论覆盖。
