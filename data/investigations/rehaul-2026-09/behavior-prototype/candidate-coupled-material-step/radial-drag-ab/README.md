# 径向双锚拖拽A/B

这是正向行为探针，不以旧Command+鼠标左键拖拽的毫米数或力度曲线为硬门。round和treble均从normal初态开始，固定与抓点相对的两个相邻真实主体边界点。target方向取「双锚重心指向抓点」的单位向量，0.25s内径向外移20mm，保持0.125s，再松手观察1s。localCells使用默认无接触；完整候选使用sharedCavity加barrier。两者共同使用同一资产、锚点、抓点、grab compliance、材料、质量和时间预算。

|形状|模式|结果|首停帧|跟随误差峰mm|边界去刚体形变峰mm|松手早期速度m/s|松手晚期速度m/s|松手早期形变峰mm|松手晚期形变峰mm|交叉/反向|median/p99每substep ms|总耗时s|
|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|
|round|localCells-disabled|运行到末帧|-|0.02897|4.432|0.027324|4.19988e-6|1.438|0.00212|0/0|1.96/4.66|0.861|
|round|sharedCavity-barrier|stalled|51|0.02323|7.393|未完成|未完成|未完成|未完成|0/0|19.87/27.87|1.784|
|treble|localCells-disabled|运行到末帧|-|0.01106|8.247|0.101951|5.61624e-4|4.425|0.05344|0/0|2.59/4.14|0.919|
|treble|sharedCavity-barrier|invalidTopology|51|0.00509|10.502|未完成|未完成|未完成|未完成|0/0|25.30/40.66|2.677|

锚点与抓点：round固定`[92,91]`、抓取`47`、径向`[0.0280097,0.999608]`；treble固定`[88,87]`、抓取`43`、径向`[0.537247,0.843425]`（精确坐标见各场景JSON）。localCells两条完成松手段，跟随、非刚体形变和运动衰减均有正向读数；这些数字不判软硬。sharedCavity加barrier两条都在松手第6帧停止，因此没有松手衰减结论，也不能把停止前的形态直接称为通过。

round停止为`stalled`，无边界近接触。最坏材料三角是triangle5、顶点`[5,90,91]`，属于body且邻接固定锚91；相对当前X的`detF=7.86581e-9`，实际signed area约`1.0e-12m²`。其完整F、边长、shape能量和局部面积差见`round-minf-triangle.json`。该事实证明支撑邻域发生近退化，尚不能单凭这一读数唯一归因为形态能量的均匀缩放零能。

treble停止帧的独立严格扫描为0组proper crossing、0反向三角。Kernel静态tolerance判到2组outer近接触：边`68-69`对`76-77`和`77-78`，最小实际gap为`1.70843e-10m`，上一已接受帧对应gap为`2.46322mm`。4个有向叉积不满足两两严格异号，所以这不是已证实的穿越；证据见`failure-geometry.json`。本批不修改已知的静态判据量纲问题。

每个失败场景JSON都保存第50帧与第51帧全部粒子坐标。4张SVG使用各形状统一世界尺度，蓝点是固定锚、红点是抓点、红叉是20mm径向target：

- `round-localCells-disabled-comparison.svg`
- `round-sharedCavity-barrier-comparison.svg`
- `treble-localCells-disabled-comparison.svg`
- `treble-sharedCavity-barrier-comparison.svg`

运行：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-radial-drag-ab.sh
```

`manifest.json`给出4条汇总，各场景JSON保留逐帧指标、关键帧坐标、失败前后坐标和outer诊断。`analyze-failure-geometry.py`与`analyze-round-minf.py`只复算已保存坐标，不运行物理。
