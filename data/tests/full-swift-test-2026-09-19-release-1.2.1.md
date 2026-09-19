# BalloonSpace 1.2.1发布前全量Swift测试

## 检测目的

这次检查用于发现1.2.1候选在完整Swift测试中的产品回归。任何本轮真实失败都会阻止正式构建，并只针对失败用例定位原因。

## 构建与命令

- 产品与测试源码版本：`8b362b00b7435e5ef48f97dd87854434e584e6de`
- 测试运行期间HEAD变为文档提交`517e00fc0965cd083eb3728e86ebcf257472164d`。这两个版本在`Sources`、`Tests`、`scripts`、`Package.swift`、`packaging`与`data/tests/amalgam.swift`上无差异。
- 命令：`scripts/dev/test_fast.sh --slow --scratch-path .build-final`
- 机器：MacBook Air，Apple M5，10核，16GB
- 系统：macOS 26.5.1（25F80），arm64
- Swift构建：SwiftPM debug测试构建，第一层8个worker

## 结果

- 第一层：进度计数完成718/718，墙钟1282秒，`swift test`退出码0。
- 第二层：执行37项，35项通过，2项跳过，0项失败，墙钟3秒，`swift test`退出码0。
- 总墙钟：1285秒。
- 跳过1：`FrameLoopProbeTests.testWatchdogDetectsAndRecoversAStalledFrameLoop`，本机测试进程没有取得CADisplayLink回调。
- 跳过2：`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，当前只有原点为`(0,0)`的单屏，无法区分两种坐标解释。
- 结论：本轮测试进程没有产品测试失败，可以进入正式构建。

## 日志完整性

测试运行到约92/718时，另一个任务错误地把3份当日历史`test-fast`日志从HEAD恢复。runner继续向恢复后的文件追加，所以本轮第一层1至92的逐项原始输出丢失，93至718连续保留，第二层完整保留。测试进程没有中断，第一层和第二层的直接退出码均为0。

runner最终汇总中的「隔离重跑合计失败=2」不属于本轮。它来自被恢复的旧历史前缀，其中记录了旧worktree的`SqueezeReleaseThresholdTests.testRetreatedBalloonReturnsOnlyAfterTheWindowStopsPressingIt`失败。运行前备份和受污染日志中的失败用例、行号、数值完全一致。本轮同名用例出现在当前进度623/718，第一层最终退出码为0。

原有3份历史日志已在归档后从当前HEAD恢复。本次未因日志缺口重跑全量。

## 证据

- `full-swift-test-2026-09-19-release-1.2.1-layer1-from-93.log`：本轮第一层93至718的连续原始输出。
- `full-swift-test-2026-09-19-release-1.2.1-layer2.log`：本轮第二层完整原始输出。
- `full-swift-test-2026-09-19-release-1.2.1-contaminated.log`：runner运行结束时的受污染合并日志，用于核对恢复前缀与追加边界。
- `full-swift-test-2026-09-19-release-1.2.1-runner-summary-contaminated.log`：runner原始汇总，保留错误计入旧前缀失败的原文。

