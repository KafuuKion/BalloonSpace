# deflated启动首步诊断

日期：2026-09-21

基线：main的`b943502`。本目录只复制并追加只读诊断到scratch构建，不修改归档候选的`Kernel.swift`、旧证据、产品`Sources`或`Tests`。真实输入仍为`Resources/meshes/round.balloonmesh`和`treble.balloonmesh`，质量、EA、shear、面积compliance、`dt=1/120s`、2个substep和每substep8次iteration均沿用`candidate-local-shape`。

## 问题与方法

待定位现象是无重力、无ground的deflated初态在inflation首帧失败。首帧fill为`0.5/60=0.0083333333`。诊断在一次XPBD迭代的distance、triangle、area、velocity回算后分别记录最小`detF`及三角索引、边界真交叉、边界和内点相对步初的最大位移、净面积、面积目标、两种压力、最大边应变与约束乘子。发现首坏阶段后立即停止，不使用失败状态继续模拟。每条baseline保留全部初始粒子和首坏粒子，便于离线复算。

`prepare-instrumented-kernel.sh`把归档`Kernel.swift`复制到`${TMPDIR:-/tmp}`后追加`KernelInstrumentation.inc.swift`。`run.sh`以`swiftc -warnings-as-errors -O`构建并运行。基线命令实际墙钟约5.3s，所有原始报告在`results/`。

## 代码确认

归档Kernel每个iteration的顺序是distance、triangle、area。全局area约束的梯度只写入rings中的边界节点，独立内点在该阶段梯度为0。首帧面积目标相对deflated真实面积增加：round为0.00115911685m²，treble为0.00115367117m²。此时triangle形态强度由fill的smoothstep得到约0.000824，因此不能把normal强度的局部截面支撑假定为首帧已生效。

## baseline实测

|形状|首坏阶段|首坏`min detF`|首坏三角|边界真交叉|边界最大位移|内点最大位移|面积残差|
|---|---:|---:|---:|---:|---:|---:|---:|
|round|第1个substep、第1个iteration的area后|-3.66711|8|0|59.5671mm|0.0053mm|+0.00203994m²|
|treble|第1个substep、第1个iteration的area后|-0.543741|471|34|49.5790mm|0.0023mm|+0.000768552m²|

两形状在distance后和triangle后均保持有效。round的`min detF`从初始0.0244261变为triangle后0.0245168，treble从0.0490638变为0.0489869；紧接着的第一次area投影产生首个反向单元。归档标准Kernel没有在iteration内部停下，继续到步末才返回`invalidTopology`，所以标准步末结果不是首坏状态。

## 已完成的短对照

这些对照只用于定位，未通过的结果不标为成功。

|对照|round|treble|结论边界|
|---|---|---|---|
|fill保持0的一步|`min detF=0.0244202`，0交叉，边界最大位移0.1579mm|`min detF=0.0490569`，0交叉，边界最大位移0.2041mm|加气前单步没有复现失败；不代表长期held-fill0通过|
|同总`dt`改为8个substep|首个area仍坏，`min detF=-2.45754`|首个area仍坏，`min detF=-0.459745`|一个合理的更小子步预算未消除失效，不据此穷举积分参数|
|只关闭area|0交叉，但面积残差-0.00119404m²|0交叉，但面积残差-0.00117093m²|确认area驱动的因果作用；因为放弃面积目标，不是通过候选|
|triangle诊断性固定全强度|2交叉，`min detF=-0.0602125`|24交叉，`min detF=-0.666906`|仅把shape stiffness设为1不足以修复|
|顺序改为distance、area、triangle|1交叉，`min detF=0.00488810`|26交叉，`min detF=-0.206432`|换序不足以修复；round虽未反向但已有边界真交叉|
|fill0且只移除knot行|位置逐点不变|位置逐点不变|fill0首步的唯一材料驱动是双向knot；未跑长期对照，不能据此断言treble第14帧失败的全部成因|

## 最大位移边界节点的离线复算

`analyze-first-bad.py`只读取已留存的baseline初始和首坏全顶点，不重新运行模拟。质量严格复现adapter：2.8g按normal真实三角面积的1/3分到每个三角节点并归一保持总质量。相邻面积也取normal参考真实三角。

|形状|节点|分类|首坏位移|节点质量|边界质量排序|相邻三角normal面积和|初始全局area梯度长度|初始梯度/质量在边界排序|
|---|---:|---|---:|---:|---:|---:|---:|---:|
|round|1|neck、knot|59.5671mm|8.01706e-8kg|1/96，最低|6.31654e-6m²|0.00224171m|1/96，最高|
|treble|94|neck、knot|49.5790mm|1.15383e-7kg|1/144，最低|9.04482e-6m²|0.00310412m|1/144，最高|

两者都只邻接1个真实三角。这一结果支持以下推断：全局面积行的边界梯度乘逆质量后，把首帧目标增量集中到了最低质量的结口细部，而内点在area阶段没有直接响应。它是选择分布式局部面积驱动的依据，不是增加质量下限或重分配质量的依据。

精确area投影前瞬时顶点没有留存，因此对应的精确梯度长度标为未量。表中的初始梯度由精确初始顶点复算。`results/max-boundary-displacement-nodes.json`另保留首坏后梯度，但该值不冒充实际施加area投影时的梯度。

## 事实、推断与未验证

代码确认：area阶段只直接移动边界；首帧triangle形态强度很低。实测：两形状第一次非法拓扑都紧接第一次area投影出现；首坏时边界位移比内点大约4个数量级；最大位移节点都是最低质量的knot节点；fill0单步不坏；一个8substep预算、全强度triangle和换序均未修复。推断：全局面积行与边界到内点的局部耦合在启动瞬间不匹配，是当前首帧失效的直接结构原因。未验证：没有把长期held-fill0失败完全归因于knot，没有区分所有可能的离散积分影响，没有测精确area投影前梯度，没有验证碰撞、CCD或产品手感。

检查失败后的动作：若任何baseline在distance或triangle阶段先坏，应否定「area是首坏阶段」并回查对应约束；若初始/首坏全顶点缺失，应停止离线节点归因；若质量和不是0.0028kg或三角面积和不等于normal净面积，应否定节点质量结果并修复复算脚本。当前三项检查均满足。
