# Local-curvature稀疏接触修正Release回归

本轮统一Release回归于2026-09-30T14:19:04Z至14:21:21Z完成，整体exit0。基线HEAD为`740d572e77dae8f6a4ef56cdfdb8e51a955bfab7`，tracked worktree diff的SHA256为`f7e701f0af8f53f2ec948685207b5b2b7bf62b756839a078471e36acb1bde841`。启动时的生产及测试源码快照保存在`source-at-start/`，三份文件哈希见`source-at-start-sha256.txt`。

4路Release测试构建`swift build -c release --build-tests --jobs 4 -Xswiftc -enable-testing`于14:19:05Z开始、14:20:14Z结束，exit0。9路定向门于14:20:14Z至14:20:23Z运行，exit0，SwiftPM进度101/101；门包含`LocalCurvatureSparseSolveTests`的5个方法，以及World contact-row、Accelerated Schur、力平衡、静态边界、energy、tracker、Dock、点击穿透、输入路由和窗口接触渲染几何测试。9路慢门于14:20:23Z至14:21:15Z运行，exit0，SwiftPM进度1089/1089。该进度是runner进度，不应解释为XCTest真实执行数或跳过数。

7个共享屏幕或Metal相关套件随后于14:21:15Z至14:21:21Z串行运行，exit0。XCTest报告38项、1项跳过、0失败；跳过项是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，因为当前单屏无法区分窗口内容矩形的两种坐标解释。其余37项通过。详细原始日志、阶段时间、状态和重放入口均保存在本目录。

本轮包含稀疏接触路径的精度保护回归；自动化门通过仅说明本轮测试覆盖通过，不证明Native App的`outerBudgetExhausted`、单球低帧率、多球卡顿或窗口接触表现已解决，也不构成2.0正式发布结论。后续独立探针入口为`data/investigations/window-contact-2026-09-30/compile-local-curvature-precision-probe.py`与`run-local-curvature-precision-probe.py`，目前尚未运行。
