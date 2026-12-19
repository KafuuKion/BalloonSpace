# Donut混气水静置采样

2026-12-12的Release测试中，Donut在最后一次充水后沿地面往返滚动，行程和运动动能逐渐减小，10.40秒后入睡。此场景没有持续自行加速或漂移，保留现有物理。

## 场景与结果

- 使用实际World的Donut单腔入口。气球在标准重力下出生并打结，关闭球皮与气嘴漏气，通过正常指令充水3次，每次间隔1秒。场景只有一只球，没有窗口。显示液面，保留默认接触片摩擦和休眠。最后一次充水完成后，以60Hz、每帧4个子步记录900帧。
- 相邻转向点之间的横向行程依次为59.47、15.28、3.99、1.60、0.67、0.26mm。前10秒每2秒区间内，水平速度与反号角速度的相关系数为0.996–1.000。按顶点实际位移估算的运动动能峰值依次为3.2466、0.2726、0.0406、0.00551、0.000963mJ。
- 水重力势能从首个采样帧到入睡下降6.79mJ。入睡前最后60个清醒帧内，水平移动范围为0.230mm，转角范围为0.0745°。第624帧入睡，至第900帧质心与转角逐帧保持一致。

## 复核入口

- [定向测试](../../../Tests/BalloonCoreTests/WetRestTraceTests.swift) `WetRestTraceTests/mixedDonutSettlingTrace`，用Release测试产物执行，耗时6.332秒。回执为`$TMPDIR/bs-dec12-shared/release-tests-low-regressions.log`第123–127行。
- 原始轨迹为`$TMPDIR/balloonspace-test-data/dec12-wet-rest/donut-mixed.csv`，SHA-256为`c01fbb011968933fb6ec0be605ccde9a7bc3e37da706fa4fd033e34a90434879`。同目录的`analyze.py`可复算转向点和分段结果。
