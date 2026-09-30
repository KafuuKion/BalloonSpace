# 四球接触链allocation成本对照

该场景使用同一设置和4个真实网格，正常调用Facade手势形成cross-contact链，输入是合成轨迹，不是Native用户轨迹回放。原始基线为`../build4-valid-settings/grab-chain-12-frames-0.36mps.ndjson`，候选为本目录`grab-chain-12-frames-0.36mps.ndjson`，汇总脚本和两条轨迹、SHA256见`../../analyze-allocation-cost.py`与`../../current-allocation-cost/comparison-summary.json`。

从两条raw NDJSON重算，均为16次step且执行相同状态：跨球接触行于grabMove第3步首次出现，最多8行，4体岛实际求解，12次grabMove推进0.2秒，松手后两步继续，最终无拒帧且全部Grab标志清除。总Facade step墙钟由1260.417039ms降到763.608834ms，峰值由176.976833ms降到80.669333ms，降幅39.42%；最大轮廓点差2.08534e-10m，worldTime、积分时间、接触行和求解状态逐帧相同。

计时使用单调时钟，只包含`facade.step`调用；Frame记录序列化/写盘发生在停止计时后。它是合成物理步墙钟成本，不是CPU耗时、Native交互延迟或60fps产品验收。build4用户反馈仍有明显延迟，不能用本场景结果宣告卡顿已解决。
