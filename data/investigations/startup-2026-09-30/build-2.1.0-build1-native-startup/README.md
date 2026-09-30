# BalloonSpace 2.1.0 build1原生只读运行态

安装包`build/BalloonSpace-2.1.0.app`的16项构建核验均通过，版本2.1.0、build1、BuildInfo revision`cd3feda`，Release配置，签名验证通过。源码提交为`cd3feda`。只读运行态检查于2026-09-30T16:24:38.531Z启动，目标进程与revision匹配，采样脚本于16:24:49.188Z完成，随后quit命令返回0，精确进程名检查无匹配。完整启动和关闭记录见`launch-and-shutdown.json`，包核验见`../build-2.1.0-build1-verification.json`。

脚本记录32/32组连续只读IPC采样，采样间隔配置为0.25秒，每组依次读取ping、metrics、list及只读retreat快照。所有命令exit0，目标实例匹配；32条World2均为`published`、`world2Failure=null`、并行度上限4、`world2IsolatedPreview=false`、powerLevel=`full`、slowDownFactor=1、`displayLinkPaused=false`。4个气球ID`1,2,3,4`在所有list读数中稳定，32条retreat读数均为4只普通层气球、无可疑项、未退避、reason=`无`。球体报告的坐标在首尾样本间发生变化，详见复算JSON；这不是受控动作，不能作为运动响应或交互延迟验收。

`physicsStepMilliseconds`的32个样本按nearest-rank复算为：最小14.386ms，均值27.976ms，p50 23.318ms，p95 45.936ms，p99与最大值均为47.382ms。该值是采样时报告的单步物理耗时，不是FPS。retreat文本快照首尾tick由17推进至368，simTime由0.271s推进至6.117s，增量分别为351 tick与5.846s。对应整段观察墙钟为9.287s，simTime增量/观察墙钟为0.6295。墙钟包含命令顺序执行及采样间隔，而tick和simTime只取首尾两次快照；该比例是描述性读数，不能解释为稳定模拟速度或CPU占用。

采样器明确标记GUI FPS与Dock点击未验证。日志里的`frameStatistics`是App回调文本，不是球体运动FPS或GPU实际呈现帧率；并行度4是配置上限，不证明四个worker实际并行运行。此次无设置写入、场景重置、显式动作或屏幕捕获。原始数据为`release-runtime-sample.json`，独立复算脚本为`recompute-runtime-sample.py`，结果为`recomputed-summary.json`。
