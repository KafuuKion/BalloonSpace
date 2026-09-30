# 物理循环局部成本Release回归

第五轮回归于2026-09-30T14:57:39Z至15:01:10Z完成，整体exit0。基线HEAD为`de011acb0ef0830adbbd4761f3c8ce735b4a0833`，启动时tracked diff SHA256为`a27511e0d2bc4903e94993c41b949f1d6b09fd49890bfbab3295f0fb14459c81`。源码快照为`Kernel.swift`、`World.swift`和新增`FeasibleAreaAllocationTests.swift`，路径与SHA256在`source-at-start-files.txt`和`source-at-start-sha256.txt`。

本轮生产改动针对每步局部开销：三角面积标量计算、取消局部曲率重复DOF检查的临时Set分配，以及窗口SDF按body范围懒计算并缓存数组；测试用2000个确定性随机几何和边界输入与冻结旧实现按bitPattern逐项比对。新增四项方法为`testTwoThousandDeterministicGeometryInputsAreBitExact`、`testLinearNearZeroQuadraticAndPositiveRootOrderingAreBitExact`、`testDiscriminantRoundingIllegalStartOrientationAndNonfiniteInputsAreBitExact`、`testKernelLimitingTriangleAndTieOrderUseTheSameOldScale`。

4路Release enable-testing构建于14:57:39Z至14:59:53Z完成，exit0；9路定向门14:59:53Z至15:00:03Z，exit0，SwiftPM进度105/105；9路slow完整Package门15:00:03Z至15:01:04Z，exit0，SwiftPM进度1093/1093。SwiftPM进度仅为runner进度，不是XCTest真实执行或跳过数。7个屏幕/Metal套件15:01:04Z至15:01:10Z串行，exit0；XCTest报告38项、1项因单屏无法区分非(0,0)坐标解释而跳过、0失败，其余37项通过。完整原始日志、命令、时间和状态见本目录。

自动化回归验证此次数值等价与相关接线，不证明native性能或用户卡顿已解决。用户对build4反馈窗口挤压几何通过，但残余较大延迟、性能未验收；build4包为revision`de011ac`，而本轮工作树在该基线上另有未提交`Kernel.swift`与`World.swift`改动，因此本轮测试结果不能自动等同于已安装build4包。后续allocation成本探针单独准备在`data/investigations/window-contact-2026-09-30/current-allocation-cost/`，尚未执行。
