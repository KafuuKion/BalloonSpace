# normal真实边长单因子诊断

日期：2026-09-21。前置commit：`651bf518d8ba5484fb645b6aa6e879c52c604cd8`。命令：`bash data/investigations/rehaul-2026-09/behavior-prototype/run-normal-rest-diagnostic.sh`。墙钟约4.8s。每个shape从normal真实三态顶点出发，无重力运行60步。

相对权威baseline只改变一个因素：membrane与neck的distance constraint静息长度从资产`unstretchedEdgeLength`改为normal帧对应真实边长。knot仍用deflated两结口节点间距，EA、B、面积柔度、抓取柔度、阻尼、转角参考、质量、`dt=1/120s`、2子步和8轮迭代均不变。baseline目录未覆盖。

|shape|baseline normal|反事实normal|去刚体形变峰值|root宽初始到末态|颈轴长初始到末态|末态面积残差|完成小步成本中位/p99|
|---|---|---|---:|---|---|---:|---|
|round|60步无拓扑失败，但峰值漂移71.3mm、末态root宽41.2mm|60步无failure、0新增真交叉|0.170mm|11.531到11.269mm|4.245到4.198mm|1.38e-11m²|60.5/128.0us|
|treble|首步新增3个真交叉并`invalidTopology`|60步无failure、0新增真交叉|0.298mm|7.994到7.810mm|7.207到7.116mm|-1.14e-9m²|106.0/131.0us|

round与treble初始2D有效压力绝对值均小于3e-13N/m，末态分别为-2.77e-7N/m与2.28e-5N/m；面积几乎不需要施压即可保持。峰值边应变诊断分别为0.0516与0.0623，主要剩余扰动包括未改变的knot静息宽度。反事实没有把输入改成逐帧目标顶点动画。

这个结果支持一条有限结论：baseline在normal状态的大漂移和treble首步交叉主要由legacy未拉伸边长带来的预应力触发，而不是normal真实轮廓、孔环、质量或固定积分预算单独造成。它不能证明normal是含张力的静态平衡，也没有验证充放气、颈同时长宽、拖拽、松手、静置或材料最大伸展，因此不构成模型或产品验收通过。

`summary.json`保存两条摘要；逐帧CSV保留面积、两种压力、neck长宽、去刚体形变、真交叉、应变和实际完成小步成本；SVG保存首末帧。
