# Prepared frozen-damping四球接触链压力结果

该场景用同一设置和4个真实网格经normal facade动作构造grab链，12次grabMove中存在真实跨球接触行；它是合成轨迹，不是Native用户轨迹回放。baseline是`../allocation-cost/grab-chain-12-frames-0.36mps.ndjson`，frozen-damping候选是本目录同名文件。分析脚本为`../../analyze-frozen-damping.py`，逐帧数据重算与SHA256见`../../current-frozen-damping/comparison-summary.json`。

两条轨迹均16个Facade step，grabMove第3步首次出现cross rows，最多8行，最终求解4体岛；无拒帧，松手后抓取标志全清，步数、worldTime、跨球接触行、split/freeze/defer、岛体数、solve数和pair状态逐帧相同。step墙钟总和从763.608834ms降至721.343125ms，下降5.53%；单步中位64.080ms降至59.424ms，最大80.669ms降至74.986ms。最大轮廓点差2.76575e-11m。

Facade step用单调墙钟计时，记录序列化/写盘发生在计时停止之后。与allocation成本候选比较的模块及47个Release对象集合经`object-source-provenance.json`校核相同；时间值不是CPU时间或GUI FPS。该合成场景结果不能代表Native用户延迟、60fps或2.0发布验收。build4安装包仍是de011ac；本探针使用de011ac加后续工作树源码修改。
