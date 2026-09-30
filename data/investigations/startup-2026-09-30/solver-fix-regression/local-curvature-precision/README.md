# 局部接触矩阵表示精度回归

本轮Release回归于2026-09-30T14:27:23Z至14:29:42Z完成，整体exit0。基线HEAD为`740d572e77dae8f6a4ef56cdfdb8e51a955bfab7`；启动时tracked worktree diff的SHA256为`58d6aca4e363148b8a9bd3508cfeee23322addeb5402dfaae16887d97f2faf7c`。启动源码快照包括`Kernel.swift`、`PortableSparseCholesky.swift`和`LocalCurvatureSparseSolveTests.swift`，相对路径及哈希见本目录`source-at-start-files.txt`、`source-at-start-sha256.txt`。

本轮在局部曲率折叠判断上加了数值精度保护：候选对角的浮点间隔需不大于原K0对角尺度乘sqrt(machine epsilon)，否则该行保留原Schur表示；不调整曲率或物理收敛条件。五项新增回归方法分别覆盖高曲率旋转条件、无效曲率及不定基矩阵拒绝、重复自由度整行更新、乱序支持与缺失槽位、完整梯度下的大相反力。

4路Release测试构建从14:27:24Z到14:28:31Z，exit0。9路定向门从14:28:31Z到14:28:41Z，exit0，SwiftPM进度101/101。9路slow完整Package门从14:28:41Z到14:29:36Z，exit0，SwiftPM进度1089/1089。上述进度是SwiftPM runner进度，不能当作XCTest执行总数或跳过数。7个共享屏幕或Metal套件串行层从14:29:36Z到14:29:42Z，exit0；XCTest报告38项、1项跳过、0失败。唯一跳过为`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，当前单屏无法区分窗口内容矩形的两种坐标解释，其余37项通过。原始阶段日志、时间和可重放脚本均在本目录。

本轮自动化回归通过不代表Native App卡顿、`outerBudgetExhausted`或窗口接触差异已解决，也不构成2.0正式发布结论。独立压力探针使用精度保护后的源码，入口为`data/investigations/window-contact-2026-09-30/compile-local-curvature-precision-probe.py`和`run-local-curvature-precision-probe.py`，输出到`current-local-curvature-precision/`；运行状态和结果另行记录。
