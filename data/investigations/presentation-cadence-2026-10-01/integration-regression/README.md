# 呈现与物理发布诊断的Release接线验证

2026-10-01。root已将data候选接入生产App，版本配置为2.1.0build2。只改App诊断、IPC字段、渲染回调文字与版本号，没有改8份数学镜像、物理参数、渲染颜色或提交顺序。诊断仅在启动环境`BALLOON_FRAME_CADENCE_DIAGNOSTICS=1`时启用；默认不分配计数缓冲、不加锁计数、不注册呈现回调。

实际运行由[run-integration-regression.py](../run-integration-regression.py)执行，基线HEAD为`79e9e8b`加保存的工作树diff及6份诊断源码/测试副本。完整233份Swift源码加Package和Info的前后SHA在本目录，运行期间源码及HEAD均未漂移。开始UTC18:44:59.568627，结束18:47:58.660030。构建与测试错峰，没有启动App或并发性能测量。

|阶段|实际配置|墙钟秒|结果|
|---|---|---|---|
|Release测试构建|4编译workers、enable-testing|113.442|exit0|
|诊断及产品定向门|9测试workers|2.299|exit0，65/65为SwiftPM进度|
|完整slow包回归|9测试workers、slow=1、VECLIB请求=1|56.827|exit0，1109/1109为SwiftPM进度|
|共享屏幕/Metal门|7套件串行|6.486|38项，37通过、1因单屏条件跳过、0失败|

9个新增诊断计数测试的方法均在定向和完整门中执行：精确开关及disabled JSON、完整1秒观察窗及半开边界、无回调/零/未来/非法时刻、多显示器多层分桶、乱序/重复时间、旧generation失效、ring截断/陈旧呈现、物理零推进/失败/恢复/reset和2000并发回调。它们不创GPU设备或App窗口。构建日志没有新增诊断文件的warning；既有测试的未使用返回值等warning保留，不将其当失败。

串行唯一跳过项是`VerticalDualDisplayTests.testWindowInitInterpretsContentRectInScreenSpace`，当前单屏原点(0,0)无法区分其坐标条件。SwiftPM压缩进度不等于实际XCTest总数，不从1109推导精确skip数。原始argv、环境白名单、UTC、exit及哈希见[run-summary.json](run-summary.json)和四阶段log。

这些门证明诊断计数与接线编译和回归通过，没有证明实际Metal呈现率、物理运动帧率、诊断原生开销或当前交互手感。archive失败/stalled/ends-only计数接线有静态审查，但不能把纯counter测试说成这些App路径均已在原生触发；后续配对启动与释放恢复仍需保留此边界。
