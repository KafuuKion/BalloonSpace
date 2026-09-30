# 2.x后端状态诊断补充

日期：2026-09-30。

## 问题

`balloonctl ping`已经返回`world2Authority`、`world2Failure`与电源字段，但`balloonctl displays`的`DisplayStateSnapshot`没有2.x后端状态，故在2.x帧被拒绝且未发布快照时仍可能输出「没有发现异常」。`metrics`也只返回球数、CPU/GPU及物理步耗时。

## 实现

`DisplayDiagnostics`快照新增可选的`world2Authority`与`world2Failure`。诊断把`stalled`列为致命异常，把`not-published`列为警告；任何非空失败原因均列为致命异常并原样保留在报告。`published`及`not-requested`不会单独触发后端异常。快照状态由IPC从现有`world2DiagnosticState()`读取并经纯函数附加，不在诊断端解析命令行或推断后端。

`displays`结果与落盘报告携带后端状态。`metrics`新增`world2Authority`、`world2IsolatedPreview`、`world2Failure`、`powerLevel`、`powerExplanation`与`displayLinkPaused`，数据分别来自现有2.x诊断方法、世界快照及只读电源采样方法。所有变更均为只读诊断，不触碰世界状态、回退或最后合法快照。

## 针对性测试

新增`Tests/BalloonSpaceTests/World2AuthorityDiagnosticsTests.swift`，覆盖未发布快照、后端失败原文与严重级别、停摆、正常/未请求状态及快照纯值复制。按任务要求未运行`swift test`、构建或进程。

## 主agent接入信息

未改`AppDelegate.swift`。IPC使用已有接口：`world2DiagnosticState() -> (authority: String, isolatedPreview: Bool, failure: String?)`及`currentPowerPingFields() -> (level: String, explanation: String, displayLinkPaused: Bool)`。主agent可继续修复2.x后端；本诊断不改变权威后端选择，也不覆盖最新合法快照。
