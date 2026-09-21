# notes大外力单场景结果

状态：已运行，未通过。运行入口显式使用`shapeEnergy:.compressionResistant`，由同一binary比较contact disabled/barrier，没有回退旧形态能。disabled在第4帧出现2组主体严格交叉并返回`invalidTopology`；barrier在第5帧无交叉、无材料反向，但返回`factorizationFailed`，没有进入保持和松手段。按门停止，没有调参数或继续扩跑。

本场景沿用历史`notes-drag-intersection`的真实部位与确定门限点：normal初态，左音符头顶点`77...91`作为支撑侧，远侧音符头`27...41`中抓取离近侧头心最远的真实边界顶点41。固定支撑取近侧头最靠左的顶点84及其相邻真实边界点83。target从抓点沿「抓点指向近侧头心」方向`[-0.953400,0.301709]`以1.0m/s移动200mm，共0.2s；保持2s后解除grab，再观察1s。该固定小段只模拟横向反作用力，不代表产品墙约束。

同一运行入口比较`selfContact:.disabled`和`.barrier`，均使用compressionResistant形态能、sharedCavity、共同X、原质量/材料/area compliance/grab compliance、`dt=1/120s`、2substeps和固定8个Gauss-Newton外层。没有ground、window或墙接触，不复制1.x的窗口接触或抓力上限。

逐帧输出包括target与真实抓点、跟随误差、`force=norm(x_grab-target)/grabCompliance`（N）、全腔面积/压力、边界去刚体形变、速度、全边界严格交叉、排除气嘴后的主体严格交叉、非邻边最小间隙、材料反向、相对共同X最小detF、可行限步、outer诊断和耗时。关键帧保存全部粒子坐标；任一停止、严格交叉或材料反向保存上一已接受帧与失败帧全坐标。完整松手段才计算早晚速度和形变衰减。

这项测试只回答固定支撑下的大力折叠方向能否保持材料有效、避免严格穿越、产生可见形变并在松手后恢复。仅阻止交叉、跟不上target或未形成实际较大反力都不算完整通过；若实际峰值力不足，只报告覆盖不足。旧1.x的2N上限、毫米跟随数和墙接触结果不作为2.x硬门。

## 实测结果

|接触模式|停止帧|停止原因|严格主体交叉|材料反向|相对当前X最小detF|最小非邻边gap m|峰值抓力N|峰值跟随误差m|峰值边界去刚体形变m|墙钟s|
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|---:|
|disabled|4|`invalidTopology`|2|0|0.933465|0|0.194600|3.891999e-6|0.0114071|0.040706|
|barrier|5|`factorizationFailed`|0|0|0.935115|6.460986e-14|416.877109|0.00833754|0.0112969|0.144434|

表中最小值和峰值只覆盖各模式从frame0到失败帧的已执行轨迹，不是完整200mm拖拽、保持或松手统计。

disabled的两对严格交叉是边`10-11×34-35`与`11-12×32-33`。barrier第4帧把最小gap保持在6.471931e-13m，但13次更新受可行步限制，最小比例8.729198e-6；第5帧gap降至6.460986e-14m，停止行`Phi=1.738974644`、接受比例0、相对线性残差非有限。极小gap是否导致矩阵病态尚未由本probe确认，不能把推断写成根因。

barrier的416.877109N由实测`norm(x_grab-target)/2e-5m/N`得到，证明该固定支撑协议确实覆盖大外力，但不代表产品正常抓力，也不用于调整grab compliance。因第5帧停止，松手恢复未验证。本结果不能表述为新材料与barrier已经防止notes交错。

`results.json`保留逐帧数据、全部outer诊断及失败括号的完整粒子坐标：disabled为frame3到frame4，barrier为frame4到frame5。第一次运行完成物理计算后，JSON编码因非有限相对线性残差失败；随后只把该诊断字段改成可空值并增加`relativeLinearResidualWasNonFinite`，以同一物理算法重放并成功落盘。该处理没有修改Kernel、参数、停止原因或判据。

运行入口：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-large-force.sh
```
