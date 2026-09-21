# treble径向拖拽形态能量A/B

协议与round径向A/B相同，只替换为真实treble资产及其几何选择。固定节点为88、87，抓取节点为43；完整逐帧和坐标见`results.json`。

|形态能量|执行状态|相对当前X最小detF|严格交叉|材料反向|峰值抓力N|峰值跟随误差m|峰值边界去刚体形变m|松手早期到末期边界速度m/s|墙钟s|
|---|---|---:|---:|---:|---:|---:|---:|---|---:|
|scaleInvariantShear|运行到末帧|0.669354|0|0|0.254611|5.09222e-6|0.0105025|0.181692→0.00136100|10.1313|
|compressionResistant|运行到末帧|0.886255|0|0|0.386161|7.72323e-6|0.00931248|0.138148→0.000533792|12.3010|

表中最小值与峰值均取各自完整165帧轨迹，不是末帧读数。

静态segment分量纲修正后，旧能量在本协议也完成165帧，因此它不是treble上的红控制。新能量得到更高的最小detF，并完成跟手、可见非刚体形变和松手衰减。本测试只证明该支撑与径向目标下的正向行为，不按旧手感毫米数判软硬，也不把孔缩小本身列为缺陷。

运行环境与round目录的`environment.txt`相同。复现命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-compression-treble-radial.sh
```
