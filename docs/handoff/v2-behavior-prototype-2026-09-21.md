# 2.x行为短原型阶段记录

日期：2026-09-21。本记录汇总`data/investigations/rehaul-2026-09/behavior-prototype/`的真实资产短预检及第三候选的已完成有限验证。它不是产品验收、全量测试或出包记录。当前正式产品仍为1.2.2，`Sources`未改。

## 已证实的结果

首候选保留legacy未拉伸边长，以资产面积作为面积目标。在12个短场景中8个失败，不能作为2.x行为候选。该结果的输入、指标、失败门和逐帧产物见行为原型README及其`results/`。

normal真实边长诊断是隔离原因的反事实实验：只把膜和颈的距离约束静息长度改为normal真实边长，其他输入与固定预算不变。round与treble的normal无重力60步均为0新增真交叉，去刚体形变RMS峰值分别为0.170mm和0.298mm。该结果支持「首候选normal漂移及treble首步交叉主要由legacy未拉伸边长预应力触发」这一有限结论，不表示normal是静力平衡，也不表示充放气、拖拽、回弹或产品行为通过。

随后normal-slack候选将膜和颈改为只抗拉，结口保留双向弹性，并使fill从0平滑激活角刚度。normal静止按候选定义成立，round由normal充至fill0.6的短段出现颈轴长和根宽变化。treble在0.133s、fill0.553333发生2个孔环真交叉，孔面积已缩至初始的6.17%，轨迹以`invalidTopology`停止。该候选不合格，不能用孔径帽或孔专用补丁掩盖该失败。

## candidate-local-shape的已完成短预检

第三候选以真实资产局部二维剪切形态行替代angle行。每个三角形取`F=Ds*inverse(Dm)`，令`C1=(|f1|²-|f2|²)/2`、`C2=f1·f2`，能量为`U=mu2D*A0*(C1²+C2²)/2`，对应柔度`alpha=1/(mu2D*A0)`，其中`mu2D=membraneEA/sqrt(normalNetArea)`。推导上，刚体运动与一致缩放为零能，局部截面变形有恢复力。膜使用normal可编辑无应力参考和单向抗拉，它不是对真实乳胶预应力或材料参数的标定；fill平滑激活形态项，原边张力和面积约束保持。

真实资产网格直接进入候选：round为324节点、550三角形，treble为382节点、620三角形。原渲染节点提升为独立物理粒子，MVC仅用于初始化，不在每步硬插值。总乳胶质量0.0028kg按normal三角面积分配给全部节点。每个三角形必须满足`detF>0`，反向或退化立即视为失败；当前没有连续防翻转保障。粒子数、质量分布和约束行数都已改变，因此不把它称为单因子实验或与前两候选宣称同计算量。

4条预检均已跑完，未出现边界真交叉或三角形反向。normal静置的round与treble边界RMS接近机器精度，这是参考定义成立的结果。normal到fill0.6共30步时，round的颈轴长为4.245到4.459mm、root宽为11.531到11.736mm、lip宽为11.327到11.501mm，最小三角面积比为0.810；treble孔面积为0.000705935到0.000733907m²，增加3.96%，颈轴长为7.207到8.012mm、root宽为7.994到8.419mm、lip宽为12.268到12.715mm，最小面积比为0.843。内核数学测试为17/17，故意错梯度负向控制为16/17，适配与指标检查为11/11。

## 待验收边界

扩大后的12场景仅4条跑完、8条以`invalidTopology`失败。完整循环在无接触条件下从deflated首步即出现三角形反向和边界交叉。几何失败检查正确记录了失败，但不表示模型已经解决，也不能把失败一概归因于缺自接触、CCD或连续防翻转。启动期充盈驱动力、低fill形态刚度、内部独立粒子的响应和积分方式之间的原因尚未隔离。下一入口先复现和定位放空启动反例，再决定模型或积分修正。这不是2.x通过，也不能归结为只剩调参数。

两条对侧固定、无地面的normal拖拽加松手已完成：均为20mm拖拽、165步、0边界真交叉、0三角反向。round和treble的去刚体边界形变峰值分别为3.398mm和3.129mm；松手前后0.25s速度均值分别为0.02096到0.007652m/s、0.01941到0.005085m/s，同窗形变峰值分别为3.398到2.007、3.129到1.120mm。这只证明隔离条件下存在局部形变与松手后衰减，不构成完整手感或产品验收。预检子步成本中位275.0us、p99为481.5us，来自Apple M5、arm64、macOS26.5.1上的`swiftc -warnings-as-errors -O`构建，原始环境输出见`candidate-local-shape/environment.txt`。本批结束后补录环境，运行期间未采样负载，因此不声称空载或正式产品benchmark；上一候选为105.0us和153.0us，但粒子和约束行数不同，不能外推应用CPU或解释为同工作量回归。

短预检预计为秒级，不触发长跑交接；若后续预计≥1小时，按开发指引2.7由需求方运行一行bash，结果增量保存并以任务标识、commit、时间和输出路径回溯。未运行全量测试，未出包，未改`Sources`。

## 可回溯记录

- 基线与场景定义：`data/investigations/rehaul-2026-09/behavior-prototype/README.md`
- normal单因子诊断：`data/investigations/rehaul-2026-09/behavior-prototype/diagnostics-normal-rest/README.md`，前置commit`651bf518d8ba5484fb645b6aa6e879c52c604cd8`
- normal-slack短预检：`data/investigations/rehaul-2026-09/behavior-prototype/candidate-normal-slack/README.md`，前置commit`2d1cbf1b9dca3adaf55c9e2d52def230d2be4610`，留档commit`16a8564`
- 最终归档来源：`codex/v2-behavior-probe`的commit`a6174f6`；本仓库保留的原始目录为`data/investigations/rehaul-2026-09/behavior-prototype/`，其中废弃成本口径证据为`__deprecated/results-pre-cost-fix-2026-09-21/`。
