# 2.x行为短原型阶段记录

日期：2026-09-21。本记录汇总`data/investigations/rehaul-2026-09/behavior-prototype/`的真实资产短预检及正在进行的第三候选设计。它不是产品验收、全量测试或出包记录。当前正式产品仍为1.2.2，`Sources`未改。

## 已证实的结果

首候选保留legacy未拉伸边长，以资产面积作为面积目标。在12个短场景中8个失败，不能作为2.x行为候选。该结果的输入、指标、失败门和逐帧产物见行为原型README及其`results/`。

normal真实边长诊断是隔离原因的反事实实验：只把膜和颈的距离约束静息长度改为normal真实边长，其他输入与固定预算不变。round与treble的normal无重力60步均为0新增真交叉，去刚体形变RMS峰值分别为0.170mm和0.298mm。该结果支持「首候选normal漂移及treble首步交叉主要由legacy未拉伸边长预应力触发」这一有限结论，不表示normal是静力平衡，也不表示充放气、拖拽、回弹或产品行为通过。

随后normal-slack候选将膜和颈改为只抗拉，结口保留双向弹性，并使fill从0平滑激活角刚度。normal静止按候选定义成立，round由normal充至fill0.6的短段出现颈轴长和根宽变化。treble在0.133s、fill0.553333发生2个孔环真交叉，孔面积已缩至初始的6.17%，轨迹以`invalidTopology`停止。该候选不合格，不能用孔径帽或孔专用补丁掩盖该失败。

## 正在实施的第三候选

第三候选以真实资产局部二维剪切形态行替代angle行。每个三角形取`F=Ds*inverse(Dm)`，令`C1=(|f1|²-|f2|²)/2`、`C2=f1·f2`，能量为`U=mu2D*A0*(C1²+C2²)/2`，对应柔度`alpha=1/(mu2D*A0)`，其中`mu2D=membraneEA/sqrt(normalNetArea)`。推导上，刚体运动与一致缩放为零能，局部截面变形有恢复力。fill仍平滑激活，原边张力和面积约束保持。

真实资产网格直接进入候选：round为324节点、550三角形，treble为382节点、620三角形。原渲染节点提升为独立物理粒子，MVC仅用于初始化，不在每步硬插值。总乳胶质量0.0028kg按normal三角面积分配给全部节点。每个三角形必须满足`detF>0`，反向或退化立即视为失败；当前没有连续防翻转保障。粒子数、质量分布和约束行数都已改变，因此不把它称为单因子实验或与前两候选宣称同计算量。

## 待验收边界

第三候选最多运行既有normal场景和短充气反例。若失败，本轮停止，不再衍生更多候选。尚无第三候选结果，不能写作通过。短预检预计为秒级，不触发长跑交接；若后续预计≥1小时，按开发指引2.7由需求方运行一行bash，结果增量保存并以任务标识、commit、时间和输出路径回溯。未运行全量测试，未出包，未改`Sources`。

## 可回溯记录

- 基线与场景定义：`data/investigations/rehaul-2026-09/behavior-prototype/README.md`
- normal单因子诊断：`data/investigations/rehaul-2026-09/behavior-prototype/diagnostics-normal-rest/README.md`，前置commit`651bf518d8ba5484fb645b6aa6e879c52c604cd8`
- normal-slack短预检：`data/investigations/rehaul-2026-09/behavior-prototype/candidate-normal-slack/README.md`，前置commit`2d1cbf1b9dca3adaf55c9e2d52def230d2be4610`，留档commit`16a8564`
