# 绳交互非性能候选留档

2026-10-01Root集成终点：原子重连后端、AppDelegate回调和真实场景身份队列均已应用；4路Release编译及统一功能回归完成，466通过、1单屏跳过、0失败，164个必需方法全部覆盖。新增后端/UI16项与重连队列方法全部通过。原始编译及夹具失败继续保留，下方未编译/未接线段落为历史过程。build18正在整理，新的真实鼠标体验仍待验收；中段输入接口仍未注入生产，没有宣称完整绳力学完成。证据见data/nonperformance-product-regression-2026-10-01/runs/edr-native-default-correction-v2/execution.json。

日期2026-10-01，基线HEAD5621d86，2.1.0build17。source目录保存本任务四份输入/UI源码与测试候选，appdelegate-endpoint-menu-unapplied.patch仅为Root接线参考，未应用。状态及判定依据见`docs/handoff/rope-nonperformance-followup-2026-10-01.md`。语法parse通过，不等于编译或运行测试通过。Root新增原子后端接口后须刷新此源码证据并记录最终命名/测试结果。

实际执行的轻量验证命令：`swiftc -frontend -parse Sources/BalloonSpace/ConnectionInteractionRequest.swift Sources/BalloonSpace/ContextMenuController.swift Sources/BalloonSpace/InputRouter.swift Tests/BalloonSpaceTests/ConnectionFollowupInteractionTests.swift`。exit0，无输出。未运行大型编译、测试、性能测量或App。

后端授权追加：四份Source必要连接命令接线已直接应用，三份Tests新增8项方法；backend-baseline保存开始时版本，backend-only-independent.diff用于与外部World.swift性能装配独立合并。七文件语法parse exit0，未编译运行。后端状态见backend-verification-status.json，最终Root集成命令为reconnectConnectionToWindowEdge(connectionID:windowID:anchor:)。

首次Root统一Release构建错误来自测试写private(set)的connections，未进入测试运行。现已把夹具改为合法窗口运动及World.step产生真实储能；仅测试和本目录源码证据更新，生产代码未改。待Root重建。
