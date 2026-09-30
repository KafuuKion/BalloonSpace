# Prepared frozen-damping单球40帧压力结果

该探针从2026-09-30T15:36:23.135Z运行至15:36:26.852Z，exit0，40帧完整且无step失败。固定场景为bunny、0.36m/s、旋转90度、dt=1/60秒、wide角、地面接触。编译与运行记录、源码diff、源码快照和日志位于本目录。

单球40帧step墙钟总和为2.657957秒，中位39.166ms，最大449.952ms；同一allocation成本候选对照为2.729800秒、中位43.972ms、最大453.045ms，总和下降2.63%。两条轨迹均40帧、无失败、split合计1、无冻结和deferral；worldTime、windowPairReading及admission等读取逐帧一致，最大轮廓点差1.05768e-9m。数据由`data/investigations/window-contact-2026-09-30/analyze-frozen-damping.py`从两份原始NDJSON重算，完整指标和SHA256见本目录`comparison-summary.json`。

计时围绕`scene.step`及帧后提取近接触点统计，NDJSON序列化/写盘在停止计时后，不包含在内。它是墙钟时间，不是CPU时间或GUI FPS。固定强压场景均仍超过60Hz帧预算，亦不复现Native交互路径。不能据此宣称用户端卡顿已消失。
