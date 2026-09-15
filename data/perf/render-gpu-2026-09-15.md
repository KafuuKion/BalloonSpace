# Metal渲染GPU耗时（P3验收：60 Hz下20只 ≤ 3 ms）

- 机器与构建：Apple M5, 16 GB, macOS 26.5.1, `swift build -c release`
- 场景：离屏2560×1600，N只气球（七个形状轮流）在13.6英寸1:8等效区域内密排，逐帧由`PhysicsWorld`推进后渲染
- 指标：`MTLCommandBuffer`的GPU时间戳（`gpuEndTime - gpuStartTime`），轮廓细分级2、预平滑2遍

| 气球数 | GPU中位数 ms | 99分位 ms | 最大 ms | 三角形总数 |
|---|---|---|---|---|| 20 | 0.358 | 0.371 | 1.801 | 16486 |
| 60 | 0.694 | 0.709 | 1.889 | 50018 |
