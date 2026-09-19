# B17 mask准备的CPU内部分解（12只球合计，中位）

- 带片生成（3×`selectionBand` + flatMap）：0.873ms
- 顶点缓冲创建（每球`makeBuffer`）：0.317ms
- 世界包围框（5次map/min/max）：8.945ms
- mask pass编码：0.070ms
- mask准备合计：10.200ms
