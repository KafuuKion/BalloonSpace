# Cohort装配最终回归和测时记录

本次回归的HEAD为`e6ee598fd7708583121f89e7998602fbfc5bcb94`，时间为2026-09-30 21:50:30Z至21:53:22Z。四个阶段均exit0：Release build测试产物91.743秒，9进程并行full-slow派发1131个测试65.135秒，屏幕相关用例串行6.467秒，关闭observer的cohort分组装配独占benchmark8.926秒。run-summary与inputs记录HEAD相同，Source哈希映射共241项，与source-hashes-after逐项相同，`source_drift=false`、`head_drift=false`、整体`passed=true`。这里的1131是并行阶段日志中的完整派发序号，不是原始日志逐项打印的1131条XCTest通过结果；该阶段退出码为0，独立屏幕阶段提供了逐项测试结果。

9进程阶段明确传入`--num-workers 9`，并将7个屏幕相关测试套件从并行阶段排除后串行执行。串行日志启动38个用例，其中37通过、0失败、1跳过。跳过项是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，原因是当前单屏没有原点非(0,0)的显示器。cohort独立benchmark阶段2个用例均通过。

独立benchmark日志完整解析为120条独立四球帧和32条四球碰撞帧，帧号连续、AB/BA交替，碰撞帧两边segment数均为4，最大求解岛体数为4。独立四球总计baseline0.541826秒、cohort候选0.543032秒，候选/参考为1.002225；中位数分别4.471毫秒和4.465毫秒，逐帧配对中位比为1.002907，结果接近持平。32步碰撞场景总计baseline1.094959秒、候选1.048624秒，候选/参考为0.957683；中位数分别26.050毫秒和24.263毫秒，逐帧配对中位比0.926508。这个32步测量不能单独证明因果，也不能代表长期性能或App帧率。

本次final-regression的独占benchmark标准输出未发现XCTest消息嵌入CSV行，CSV完整连续；证据见`csv-repair-evidence.json`。断行实际发生在更早的`cohort-long-product-trajectory/cohort-nil-benchmark-exclusive.stdout.log`第635行。重算脚本只在完整验证插入的单条测试通过行、两套件摘要、三条`2 tests, 0 failures`摘要后，拼接第642行的纯数字续段，恢复原始frame507记录为`cohort-fourmesh-nil-timing,507,BA,0.006445625003834721,0.0064365833313786425,4,4`。逐行原文和source SHA见相邻目录的`paired-timing-repair-evidence.json`。

cohort-long-product-trajectory的120条独立场景与600条碰撞轨迹已由可重跑脚本从冻结stdout及两份NDJSON重新计算。重算结果与原`paired-timing-analysis.json`结构化JSON完全相等。600步场景reference总耗时6.009671秒、candidate5.748660秒，合计比0.956568；reference/candidate中位耗时6.677/6.678毫秒，逐帧配对中位比0.989844。总耗时差主要不能简单解释为稳态提速，因为多数逐帧中位耗时接近。详细行、分组统计、NDJSON案例和相等校验见`../cohort-long-product-trajectory/paired-timing-reanalysis-comparison.json`及`paired-timing-analysis-recomputed.json`。

这里的cohort指按接触组并行装配。这些结果是物理步耗时，不是App绘制帧率或光学FPS。呈现回调/发布计数的上限也不等于CPU占用。benchmark中有序AB/BA配对只提供同进程交替对比，不构成统计显著性或因果证明。
