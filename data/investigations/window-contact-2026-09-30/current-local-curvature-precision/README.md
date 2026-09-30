# 局部曲率精度保护版本的40帧压力探针

本探针于2026-09-30T14:30:51.814Z至14:31:36.878Z完成，编译与运行均exit0。程序从14:31:32.722Z运行到14:31:36.878Z，40帧完整、0失败。固定场景为bunny、0.36m/s、自由状态、旋转90度、dt=1/60秒、wide角、地面接触。输入和源码证据见本目录`build.json`、`compile.log`、`build-input.json`、`source-dirty.diff`、`source-dirty-files.txt`；源码改动仅为`Sources/BalloonWorld2/Kernel.swift`和`Sources/BalloonWorld2/PortableSparseCholesky.swift`，从Release构建模块及对象目录链接。

汇总由`data/investigations/window-contact-2026-09-30/analyze-local-curvature-precision.py`从三轮原始逐帧NDJSON重新计算，完整数据写入本目录`comparison-summary.json`。三轮均完成40帧，totalSplitCount=1、frozenIslands=0、deferrals=0，状态计数、windowPairReading和worldTime逐帧相同。精度保护版相对full-gradient候选的最大轮廓点差为8.8051064e-10m；相对原Release参考最大差为1.7667360e-9m。原始输入分别为`../current-release-2026-09-30/bunny-ground-angle90-036-frame40.ndjson`、`../current-full-gradient-render/bunny-ground-angle90-036-frame40.ndjson`和本目录NDJSON。

探针Date字段是逐帧墙钟时间，计时从`scene.step`前开始，涵盖该步及其后读取帧和计算近接触点统计；NDJSON序列化与写盘在计时结束后，不包含在内。它不是CPU时间或GUI帧率。40帧墙钟时间总和，原Release为11.239703秒，full-gradient候选为11.356067秒，精度保护候选为3.114517秒，约比两者各低72%；单帧最大值依次为2.247463秒、2.264203秒、0.504048秒。该固定压力场景显示精度保护候选的求解表现改善，同时保留了相同分裂计数和状态轨迹；它仍平均约77.9ms/帧且最慢帧约504ms，远慢于60Hz单帧预算，因此不能宣称达到60fps、解决原生App卡顿，或通过实机验收。用户报告的原生多球卡顿和`outerBudgetExhausted`仍需独立验证。下一步由主执行者构建build4并安排原生验证。
