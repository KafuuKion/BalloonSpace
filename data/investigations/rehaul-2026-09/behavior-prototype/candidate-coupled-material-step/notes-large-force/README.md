# notes大外力单场景准备

状态：仅完成协议和可编译入口，尚未运行物理。需先通过round径向的新旧材料红绿、treble径向和两形状充气前3帧门，再运行本场景。

本场景沿用历史`notes-drag-intersection`的真实部位与确定门限点：normal初态，左音符头顶点`77...91`作为支撑侧，远侧音符头`27...41`中抓取离近侧头心最远的真实边界顶点41。固定支撑取近侧头最靠左的顶点84及其相邻真实边界点83。target从抓点沿「抓点指向近侧头心」方向`[-0.953400,0.301709]`以1.0m/s移动200mm，共0.2s；保持2s后解除grab，再观察1s。该固定小段只模拟横向反作用力，不代表产品墙约束。

同一运行入口计划比较`selfContact:.disabled`和`.barrier`，均使用sharedCavity、共同X、原质量/材料/area compliance/grab compliance、`dt=1/120s`、2substeps和固定8个Gauss-Newton外层。没有ground、window或墙接触，不复制1.x的窗口接触或抓力上限。

逐帧输出包括target与真实抓点、跟随误差、`force=norm(x_grab-target)/grabCompliance`（N）、全腔面积/压力、边界去刚体形变、速度、全边界严格交叉、排除气嘴后的主体严格交叉、非邻边最小间隙、材料反向、相对共同X最小detF、可行限步、outer诊断和耗时。关键帧保存全部粒子坐标；任一停止、严格交叉或材料反向保存上一已接受帧与失败帧全坐标。完整松手段才计算早晚速度和形变衰减。

这项测试只回答固定支撑下的大力折叠方向能否保持材料有效、避免严格穿越、产生可见形变并在松手后恢复。仅阻止交叉、跟不上target或未形成实际较大反力都不算完整通过；若实际峰值力不足，只报告覆盖不足。旧1.x的2N上限、毫米跟随数和墙接触结果不作为2.x硬门。

待前置材料门通过后的运行入口：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-notes-large-force.sh
```
