# Local-curvature稀疏接触修正pressure probe准备

本目录为第三轮独立观测产物目录，与`current-full-gradient-render/`、`current-full-gradient/`及current.v1对象/二进制互不覆盖。当前只有说明文件；编译脚本运行时才创建冻结源码副本、模块对象清单、二进制编译日志和运行数据。需待Release回归结束并由主执行者批准独占测量后再运行。

编译入口为`python3 data/investigations/window-contact-2026-09-30/compile-local-curvature-probe.py`。它要求HEAD为`740d572`，只链接同一`.build/arm64-apple-macosx/release`下的BalloonCore/BalloonWorld2模块和对象。编译前逐份核对两个模块的每个Swift源文件及同build目录匹配的`.swift.o`，若source新于object立即停止；同时记录module、object和source hash/mtime。dirty源码相对HEAD diff和新增/改动Swift文件副本保存在`current-local-curvature-sparse/source-snapshot/`。probe模块缓存使用`/tmp/window-contact-local-curvature-sparse-modules-20260930`，独立二进制为`/tmp/window-contact-probe-local-curvature-sparse-20260930`，不覆盖full-gradient/current.v1产物。

运行入口为`python3 data/investigations/window-contact-2026-09-30/run-local-curvature-probe.py`，固定复用同一40帧条件：bunny，0.36m/s向下，90度旋转、free/unpinned、1/60秒步长、wide窗口、无切向速度、ground enabled、无保持帧。单次运行上限30秒，记录PID、命令、UTC、return code和原始stderr/NDJSON；超时先terminate，5秒未退出再kill并标注中断。

参考probe逐帧用`Date().timeIntervalSince(started)`计时。生成的本轮probe将JSON键从易误读的`cpuSeconds`改为`dateWallSeconds`，计时来源不变；它是Date墙钟耗时，不是进程CPU时间，也包含调度、系统调用及逐帧同步写入IO。报告时同时明确probe保留NDJSON头/帧/结束记录，未把墙钟值称CPU消耗或系统FPS。

以上脚本仅准备，不已编译或执行。此probe用于第三轮稀疏接触修正独占比较；结果只能描述这个40帧输入和源码/对象的对应关系，不能脱离原生用户路径宣称2.0整体不卡顿、正式发布或全部solver预算故障已解决。
