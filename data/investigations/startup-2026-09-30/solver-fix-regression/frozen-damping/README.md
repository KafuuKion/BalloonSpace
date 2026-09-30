# Prepared frozen-damping Release回归首轮结果

第六轮首轮运行于2026-09-30T15:23:56Z至15:25:39Z整体exit1。基线HEAD为`de011acb0ef0830adbbd4761f3c8ce735b4a0833`，tracked diff SHA256为`2948d7b131fde3681d7063765226fcbea85f81d227f550e6524ba1c2f18cfb4d`；四份源码快照和哈希保留在本目录。4路Release enable-testing构建15:23:57Z至15:25:29Z，exit0。9路定向门15:25:29Z至15:25:39Z，exit1，SwiftPM runner进度109/109；失败后full slow及串行屏幕门均未启动。原始targeted.log与构建、状态、源码快照保留，不覆盖。

定向结果暴露新增`PreparedFrozenDampingTests`中的三处夹具预期问题，失败没有证明生产实现错误或对错：`testNewHalfPiecePreparesNewStartButDoesNotFreezeResidualOrWeight`第113行，所选姿态下两次准备所得`j1`按bitPattern相等；第129行，half-step与whole-step damping residual均为0，未激发该夹具希望观察的非零差异。`testObjectiveLocalDampingIsNeverPreparedAndRetainsDynamicJacobians`第179行，所选位移前后的Jacobian按bitPattern相等，未激发差异。对应日志断言原文和失败数分别是前一个测试2处、后一个测试1处。其他新增测试没有在日志中报告失败，但不能据此宣称本轮定向门通过。

新增测试源码原件是启动时冻结的`source-at-start/Tests/BalloonWorld2Tests/PreparedFrozenDampingTests.swift`，不能为修复轮覆盖此证据。测试代理仅调整夹具激发分量，不改变生产实现。更正后独立入口准备在`../frozen-damping-corrected-tests/runner/run-release-regression.sh`，该轮输出目录独立、仍要求基线HEAD `de011ac`、两个新增测试文件均在快照且方法数各4。更正后运行结果尚未产生。


更正轮于15:31:58Z至15:33:27Z整体exit0：4路Release构建、定向9路runner进度109/109、slow full9路进度1097/1097、串行XCTest38项、1项单屏skip、0失败。独立源码和日志见[更正夹具轮](../frozen-damping-corrected-tests/README.md)。首轮失败保留为fixture激发不足的历史证据，不再代表最新更正轮状态。
