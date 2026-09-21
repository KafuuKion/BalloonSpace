# treble sharedCavity交叉补测

日期：2026-09-21

这是经授权只重放同一treble sharedCavity第1至2帧的必要定位补测。`replay.json`保存上一已接受帧和第一个非法帧的全部382个粒子坐标及交叉边ID。它不是原进程实例，不能把坐标拼装成原二进制逐位同一轨迹。

一行复跑命令：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/shared-cavity-first3/crossing-replay/run.sh
```

补测与原跑的宏观读数一致到舍入量级：第1帧和第2帧实际面积差分别为-5.20e-17m²和-3.47e-18m²，min detF差分别为2.33e-14和1.31e-14；stopReason、failure、完成substep数、交叉计数和反向计数完全相同。耗时受单次运行波动影响，原跑为6.156/3.934ms，补测为17.140/5.099ms，不作逐位复现依据。

|交叉对|edge A分类|edge B分类|上一已接受帧线段最短距mm|edge A两端点位移mm|edge B两端点位移mm|非法帧4个有向叉积m²|严格异号|
|---|---|---|---:|---|---|---|---|
|P1：67-68×77-78|outer-body，无nozzle/knot节点|outer-body，无nozzle/knot节点|1.476644|1.313616，1.175986|0.561921，0.890710|8.67252e-7，-6.11149e-6，-5.29360e-6，1.68515e-6|是|
|P2：68-69×76-77|outer-body，无nozzle/knot节点|outer-body，无nozzle/knot节点|1.452011|1.175986，1.016081|0.353617，0.561921|-7.91819e-7，1.26847e-6，9.69417e-7，-1.09087e-6|是|

4个叉积依次为`cross(A0,A1,B0)`、`cross(A0,A1,B1)`、`cross(B0,B1,A0)`和`cross(B0,B1,A1)`。两对的前两项和后两项都严格异号，因此是proper crossings，不是共线、相触或`geometryTolerance`同时用于m与m²造成的epsilon假阳性。0材料反向仍不能代表边界接触合法。

![treble sharedCavity交叉前后](crossing-comparison.png)

两对交叉都位于outer主体三叶交界凹口，不在孔环、neck或knot。现有补测只定位真实边界穿越，没有分别隔离未实现的边界接触响应与压力/材料驱动，不能据此判全腔压力定义错误。本批不改交叉判据、不加接触守门、不改实现，也不运行径向拖拽A/B。
