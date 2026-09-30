# BalloonSpace 2.0.0 build6原生只读运行态

本包在用户允许2.1多核方案提前进入2.0后，以Release 2.0.0 build6交付格式构建，BuildInfo revision`692e786`，16项版本、资源和签名核验全部通过。目录`build/BalloonSpace-2.0.0-build5.app`保留旧build5包；build6对应包为`build/BalloonSpace-2.0.0.app`。后续主线已恢复2.1.0 build1的Info配置，提交`714bf8d`；其生产代码与2.1提交`cd3feda`相同。build6和build1的版本标识不同，不要以当前主线Info配置推断此前包内容。打包来源和配置时间见本目录外的`../build-2.0.0-build6.log`、`../build-2.0.0-build6-verification.json`及提交历史。

启动与关闭验收于2026-09-30T16:31:28.003Z至16:31:38.575Z进行，脚本`passed=true`，启动、运行采样和quit均返回0；随后`pgrep -x BalloonSpace`无匹配，已核实测试进程关闭。只读采样为32/32条，目标revision匹配，四项命令均成功。World2全程`published`、`world2Failure=null`，并行度配置上限4、`world2IsolatedPreview=false`，powerLevel=`full`、slowDownFactor=1、`displayLinkPaused=false`。4只气球ID`1,2,3,4`稳定，均处于普通层、未退避且无可疑状态。

`physicsStepMilliseconds` nearest-rank复算：最小13.231ms，均值27.633ms，p50 24.693ms，p95 44.194ms，p99与最大值45.241ms。retreat报告首尾tick由29推进至367，simTime由0.479s推进至6.112s，增量338 tick、5.633s；对应首尾采样观察跨度9.547s。该跨度包含顺序IPC及采样间隔，模拟时间/墙钟比例约0.590是描述性快照，不能解释为持续速度或CPU占用。

这组32条是在默认四球场景下的只读采样，没有受控运动/用户拖动，也没有验证GUI FPS、GPU呈现FPS、Dock点击或实际并行线程数。`physicsStepMilliseconds`是单步耗时而非FPS；`frameStatistics`是渲染回调文本，不是球体运动FPS。配置上限4不证明四个worker同时运行。原始数据为`release-runtime-sample.json`，复算脚本和JSON分别为`recompute-runtime-sample.py`与`recomputed-summary.json`。build6与2.1.0 build1的采样来自不同启动且球体状态不同，不据此推断性能变化原因。
