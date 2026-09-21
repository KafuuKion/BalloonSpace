# notes接触能量尺度A/B

日期：2026-09-21

状态：已运行，两个模式均未通过。历史`notes-large-force/`证据保持不变；本目录只保存原barrier与新面积加权barrier的同一binary A/B。原barrier在第5帧数值分解失败，新候选延后到第9帧后仍数值分解失败，因此按门停止，没有运行径向和充气首3帧回归。

接入记录：上游`e72e02e`还把独立诊断提交`9851a80`中的一句`b''`说明改成更准确的`kappa*b''`。本分支未接入该诊断目录，cherry-pick时保留删除状态；Kernel、KernelTests、正式kernel README与contact-energy-scale证据按`e72e02e`接入，没有伪造缺失的诊断基线。

两种模式均使用真实notes normal初态、compressionResistant形态能、sharedCavity、共同X、原质量与材料、`dt=1/120s`、2substeps、固定8个同步外层。固定支撑节点83、84，抓取节点41，target沿`[-0.9533999323,0.3017094118]`以1m/s移动200mm，保持2s后解除并观察1s。没有ground、window或真实墙接触。

唯一变化是接触能量尺度：原barrier为`mu*dHat²*beta(d/dHat)`；新候选为`mu*A_v*beta(d/dHat)`，`A_v`是normal真实三角面积按1/3分给顶点的固定份额。`dHat`、mu、CCD、形态能量、共享压力、抓取柔度、轨迹、步长和外层预算保持相同，不扫参数。

真实资产adapter口径已从源码确认：`makeLocalShapeReference()`把`ReferenceShape.restPositions`设为包含独立内点的`materialNormal`；`makeLocalInflationReference()`和`makeSharedInflationReference()`沿用该数组，只追加三态面积与共同X。因此新候选读取的`A_v`确实来自normal真实材料三角，不是当前压缩面积、boundary-only坐标或inverseMass。

逐帧记录完整坐标、真实严格交叉、材料反向、最小gap、实际抓力、跟随误差、去刚体形变、面积/共享压力、可行限步、outer诊断和墙钟。任一模式失败后保存上一已接受帧与失败帧；新候选失败即停止后续回归。完整384帧且进入松手段后才报告释放速度和形变衰减。未交叉但卡住、分解失败、净面积冻结或无法释放均不算通过。

即使新候选完成，该固定支撑也不代表产品墙，旧手感毫米数不是硬门，颈压力门仍未满足。后续只允许按设计重放round/treble径向拖拽与两形状充气首3帧，不扩七形状、ground或window。

## 实测结果

|接触模式|停止帧|停止原因|严格交叉|材料反向|轨迹最小gap m|轨迹最小detF|峰值抓力N|峰值跟随误差m|峰值去刚体形变m|停止帧面积残差m²|墙钟s|
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
|barrier|5|`factorizationFailed`|0|0|8.723883e-14|0.935115|416.878722|0.00833757|0.0112969|-4.071960e-5|0.092594|
|areaWeightedBarrier|9|`factorizationFailed`|0|0|1.009295e-10|0.877907|1010.952136|0.0202190|0.0176781|-1.198574e-4|0.184617|

表中最小值和峰值只覆盖frame0到各自失败帧，不是完整200mm移动、2s保持或1s松手统计。原barrier与历史证据同样在frame5发生数值分解失败，但gap从历史6.460986e-14m变为本次8.723883e-14m，只能称同类故障重现，不能称逐位复现。新候选在失败前保持0严格交叉、0材料反向，并把本次A/B的最小gap提高到约1.01e-10m，但没有完成移动段。第9帧共享压力为2.397148N/m，最后outer为substep0、iteration1，`Phi=10.514636816`、接受比例0、相对线性残差非有限。该结果只确认新尺度改变了失败位置和间隙，不能称接触行为通过或已防止交错。17.6781mm是失败前的去刚体形变峰值，不是释放恢复证据。

`results.json`保留所有逐帧读数和失败括号全粒子坐标：barrier为frame4到frame5，areaWeightedBarrier为frame8到frame9。`failure-comparison.svg`在统一世界尺度显示初态、两模式的上一已接受帧与失败帧；黑方块是固定点，洋红圆点是抓点，橙色叉是当帧target。因两模式都在移动早期失败，没有拖拽结束、保持结束、释放早期或释放末态可保存，释放恢复未验证。

![同尺度失败形态](failure-comparison.svg)

`elapsedSeconds`与汇总墙钟来自Kernel入口墙钟；outer的`cpuSeconds`来自`clock()`累计CPU，不能与墙钟相加。面积加权候选仍出现数值分解失败，其矩阵原因尚未离线确认，不从间隙和非有限残差推断唯一根因。

复现命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-contact-energy-scale.sh
```
