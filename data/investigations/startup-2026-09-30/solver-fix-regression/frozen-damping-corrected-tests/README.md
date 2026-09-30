# Frozen-damping更正夹具Release回归结果

更正后第六轮于2026-09-30T15:31:58Z至15:33:27Z完成，整体exit0。基线HEAD`de011acb0ef0830adbbd4761f3c8ce735b4a0833`，tracked diff SHA256`514d3687af203e804105495f367deaeb77dc8af3e7721b69e34784378d03d574`。源码快照含Kernel.swift、World.swift、FeasibleAreaAllocationTests.swift和PreparedFrozenDampingTests.swift，逐文件SHA256在`runner/source-at-start-sha256.txt`。

4路Release enable-testing构建15:31:58Z至15:32:20Z exit0；定向9路15:32:20Z至15:32:29Z exit0，SwiftPM runner进度109/109；slow全Package9路15:32:29Z至15:33:20Z exit0，runner进度1097/1097。进度不是XCTest实际执行数或skip数。七个共享屏幕/Metal套件15:33:20Z至15:33:27Z串行exit0；XCTest报告38项、1项跳过、0失败。唯一skip为`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，因当前单屏不能区分两种内容矩形坐标解释，其余37项通过。定向门包含四个PreparedFrozenDampingTests和四个FeasibleAreaAllocationTests，runner日志列出了各项执行记录。此前夹具失败独立保存在`../frozen-damping/`，没有被覆盖。

更正轮源码仅变化Kernel.swift、World.swift及两个测试文件；方法数各4，完整diff、源状态、源码快照和阶段日志都留在`runner/`。此次全门通过支持当前prepared frozen-damping接线和测试输入，不代表用户交互延迟已经消失或build4安装包包含这些未提交源码。

同一冻结源码的两个独立合成探针也已完成，分别记录在[单球强压场景](../../../window-contact-2026-09-30/current-frozen-damping/README.md)和[四球碰撞链场景](../../../window-contact-2026-09-30/four-ball-collision/frozen-damping/README.md)。对象来源核对为同47个Release对象及同一BalloonCore/BalloonWorld2 module hashes。结果只说明这些固定场景的step wall time变动，不等于Native交互延迟、FPS或发布验收。

测试App的IPC quit请求返回连接不可达；随后精确进程名检查无匹配、确认当时已无测试App进程。不能将它描述为quit命令成功使App退出。build4用户反馈仍是窗口接触几何通过、交互延迟未验收；当前没有2.0性能通过结论。
