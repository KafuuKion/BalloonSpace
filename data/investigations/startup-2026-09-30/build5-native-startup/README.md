# Build5原生运行态复算

Build5于2026-09-30T15:43:52.203820Z至15:44:04.616793Z采集48次只读样本，包版本2.0.0 build5、revision`1046f02`。前3条指标请求发生在控制套接字可用前，未成功；后45条可读。World2 authority均为`published`、failure均为空，4只球的ID在45个有效状态快照中保持为1至4。逐球首次至末次读取的坐标变化见`build5-vs-build4-summary.json`，它只表示该短区间的状态变化，不是受控输入或运动帧率测试。

Build4同口径基线为revision`de011ac`的48条成功样本。physicsStepMilliseconds分布如下：Build4中位37.443ms、均值39.779ms、P90 50.552ms、最大61.050ms；Build5中位45.816ms、均值46.817ms、P90 57.319ms、最大70.849ms。两段运行不是配对或受控测量，期间的应用状态、启动时序与球的位置不同，分布差异不能归因于源码改动，也不能作为精确的性能退化结论。Build5包含最低20.547ms的首个有效step读数，分布描述保留该值。

`frameStatistics`文本中的渲染回调读数Build4中位58fps、范围55至60；Build5可解析的42条中位57fps、范围8至60，首批状态包含「正在读取性能数据…」等非数字状态。该值是回调统计，不是球体运动FPS，也不是GPU实际呈现FPS。记录中没有`simTime`或tick计数，因此无法从本次文件判断仿真时间或tick是否持续推进。physicsStepMilliseconds是IPC读取的单步耗时，不是帧率。

本次启动与关闭记录显示：`open -n`启动返回0，退出命令返回0并报告quitting，随后精确进程名检查无匹配。采样App已确认关闭。详细原始数据及关闭证据见`records.ndjson`、`metadata.json`和`launch-and-shutdown.json`；分析脚本为`../analyze-build5-native-startup.py`，可重算`build5-vs-build4-summary.json`。

本线程的「BalloonSpace 2.x接手保活」调度已读回为ACTIVE，目标是当前对话。其用途是每28分钟检查已授权的2.0/2.1工作是否仍有未完成项，任务中断时回到本线程读取最新状态并续做，避免重复运行，并在工作完成后停用。调度需要本地Codex执行环境可用；需要真实桌面或IPC验证时，也需测试机器处于可操作状态，并只在测试期间启动App，完成后关闭。该调度本身不证明任何运行任务已执行。

本文件与JSON只汇总已有记录，没有重新启动App、IPC、构建、测试或性能采样。Build5本机样本不是用户验收，也不解除持续卡顿或大延迟的发布门槛。
