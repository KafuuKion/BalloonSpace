# 2.0.0 build3原生碰撞采样摘要

## 输入与范围

包内BuildInfo为revision`955608d`，本次App PID为77333。IPC输入是[release-runtime-sample.json](release-runtime-sample.json)：UTC`2026-09-30T12:35:21.896Z`至`12:35:54.488Z`共32条记录，采样间隔1秒。原生线程采样输入是[build3-collision-native-sample.txt](../build3-collision-native-sample.txt)：`sample`报告PID77333、Physics线程12933个报告样本，文件头采样时刻为本地时间`2026-09-30 20:35:28.274 +0800`，即UTC`12:35:28.274Z`；本轮将其按15秒采样材料记录。

汇总由[build3-collision-native-summary.py](../build3-collision-native-summary.py)从以上两份原始材料生成[build3-collision-native-summary.json](../build3-collision-native-summary.json)，可用`python3 data/investigations/startup-2026-09-30/build3-collision-native-summary.py`重放。脚本记录每条CPU、GPU、slowDownFactor、physicsStepMilliseconds和frameStatistics回调帧率值，保留样本序号及UTC时间，以便逐条对齐，不修改或重采样数据。

## 运行态拒帧与停滞

32条里有16条World2失败，全部为`2.x frame rejected: fixed scene step failed: outerBudgetExhausted`。首次出现在第4条（UTC12:35:25.042Z），最后出现在第21条（UTC12:35:42.880Z），中间按采样索引集中在4至7、9至19，另有第21条。authority字段32条为`published`16条、`stalled`16条。第22条恢复为`published`且failure为null；这些状态是实际采样记录，不能据此判定CPU竞争是否导致或加重失败。

球数与ID全程稳定为4只、`[1,2,3,4]`，目标实例匹配32/32。simTime在第5至19条保持254.875秒，共15条、首末采样相隔14.693秒；tick在第11至19条保持15301，共9条、相隔8.411秒。前一段内第8条曾报告`published`，但tick/simTime仍未前进。第20至21条simTime又保持254.879秒。对应逐条值、world2Failure、authority、tick和simTime都在JSON的`records`中。

full模式每次物理线程调用最多传入4个substep：代码在`AppDelegate.swift`设`maxSubstepsForStep=4`并传给World2；`World2FixedScene.swift`的固定substep为1/240秒，所以factor=1时每次调用最多推进4/240秒模拟时间。这是每次调用的模拟步数/模拟时间上限，不是求解耗时上限。此次`physicsStepMilliseconds`中位数70.084833ms、最大774.706916ms，最小0.004708ms；它表示物理步耗时，不是FPS，也不会被4 substep上限约束。slowDownFactor在32条中均为1。CPU/GPU每条原值及序列统计保存在JSON中；CPU采样最高约108.81、GPU最高约30.49，不能排除与另一任务争用处理器对这些耗时的影响。

`frameStatistics`记录的回调帧率范围为2至59，但这是界面/帧回调统计，不是气球运动FPS，也不是已验证的GPU实际呈现FPS。本次采样本身标记`gui_fps_verified=false`，不能据该字段否定用户报告的运动低帧率或超过1秒的碰撞停顿。

## 采样竞争与热点边界

另一Sol的ground probe在单线程运行：bunny旋转90度为UTC12:34:24至12:35:55；heart旋转90度为12:35:55至12:36:49；heart旋转-90度为12:36:49至约12:37:24。32条IPC采样和约15秒的sample窗口与bunny probe时间重叠。heart两段在这两份采样之后开始。不能把这次native时长当作独占负载下的性能测量；同时，`outerBudgetExhausted`拒帧依然是记录到的真实运行状态，现有材料不能证明该线程竞争对它毫无影响。

旧临时文件`build3-collision-native-hotspots.json`中的函数计数不作为结论：它漏掉Swift符号名前的`specialized static`等前缀，且把sample调用树中内联/递归祖先的包含计数当成函数独占计数。新汇总不按整棵树累加；脚本只抄取`sample`明确给出的`Sort by top of stack`原始计数，保留原符号，并另加去掉一层`specialized static`/`specialized`/`static`前缀后的检索名。规范化重名不合并，调用树计数不转换为百分比，也不把Physics线程12933个报告样本误作整张top-of-stack表的分母。

原生采样全进程的top-of-stack表中，sample给出的原始计数最高项包括`__workq_kernreturn`50319、`mach_msg2_trap`38249、`semaphore_timedwait_trap`7160；模拟器相关函数中有`BoundaryIntegratedContact.evaluate`395、`Kernel.solveSparsePositiveDefinite`324、`Kernel.makeGlobalEnergySystem`281、`World.solveIsland`220。它们是sample表的top-of-stack计数，不是CPU百分比、耗时百分比或函数累计调用成本，且采样与上述单线程probe竞争重叠。未从该表推导优化结论。

## 当前发布状态

用户已验收基本交互，但性能仍不可发布。build3已捕获到物理求解`outerBudgetExhausted`拒帧，并在相邻样本中记录simTime/tick停滞。此摘要是观测与数据边界，不包含修复结论。
