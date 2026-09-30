# Allocation成本候选压力对比

本轮固定压力探针已完成，数据处理脚本为`data/investigations/window-contact-2026-09-30/analyze-allocation-cost.py`，它直接读取原始NDJSON并写出本目录`comparison-summary.json`。单球40帧输入为`current-local-curvature-precision/bunny-ground-angle90-036-frame40.ndjson`与本目录同名文件；四球16步输入为`four-ball-collision/build4-valid-settings/grab-chain-12-frames-0.36mps.ndjson`及`four-ball-collision/allocation-cost/grab-chain-12-frames-0.36mps.ndjson`。原始文件SHA256及逐项状态差异在comparison-summary.json。

单球bunny/ground压力场景中，精度保护对照40帧step墙钟时间总和3.114517秒、最大0.504048秒；allocation候选为2.729800秒、最大0.453045秒，汇总下降12.35%。两次都完整40帧、0失败，split合计1、无冻结和defer，worldTime、窗口读数、split等逐帧一致；最大轮廓点差6.9671e-10m。

四球链场景有12步真实跨球接触行，最高8行；首个非零跨球行为grabMove第3步，最终覆盖4体岛。与同设置的build4-valid-settings对照相比，16次Facade step墙钟总和从1260.417039ms降至763.608834ms，下降39.42%；峰值从176.976833ms降至80.669333ms。两条轨迹的worldTime、advancedTime、跨球接触行、split/freeze/defer、岛规模、solve次数和pair状态逐项相同；最大轮廓点差2.08534e-10m。两次均无拒帧，松手后抓取标志已清除。pair条目代表候选接纳状态，汇总跨球接触行证明场景存在跨球接触，但不能识别具体承力pair。

单球探针的Date计时由`scene.step`前开始，在该步及帧后提取/统计结束时读取；之后才JSON序列化并写盘，因此不含输出I/O。四球探针使用单调时钟围绕`facade.step`计时，写记录在读时器之后。两者都是墙钟步耗时，不是进程CPU时间或GUI帧率。

这两组固定合成/真实网格压力场景支持allocation候选减少本次求解步耗时，同时保持采样到的物理状态与轮廓近似不变。它们不是Native交互轨迹，不证明2.0用户可感知卡顿已消失、运动FPS达到60或发布验收完成。build4应用包仍是revision`de011ac`，探针候选来自该基线加Kernel/World源码改动；不要把压力结果误认为build4包自身的结果。最新源码后续变动须另行回归与原生验证。
