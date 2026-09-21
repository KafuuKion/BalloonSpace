# sharedCavity加同步自接触的充气前3帧

本实验在首2帧反例转绿且净面积继续增长后，运行round和treble真实资产的充气前3帧。输入保持deflated初态、共同`X(fill)`、sharedCavity、`selfContact:.barrier`、原材料/质量和`dt=1/120s`、2substeps、每substep固定8个Gauss-Newton外层。每帧保存全部粒子坐标和outer诊断。

|形状|完成帧|停止|净面积增长m²|面积残差m²|全腔压力N/m|真交叉|反向三角|min detF|总耗时ms|
|---|---:|---|---:|---:|---:|---:|---:|---:|---:|
|round|3|converged|1.43336e-3|2.21891e-5|-0.443783|0|0|0.977877|119.99|
|treble|3|converged|1.41549e-3|1.26048e-5|-0.252095|0|0|0.834156|150.46|

两形状均完成3帧，面积增长且没有真交叉或材料反向。treble第2帧有3次几何可行限步，最小比例0.0541277，第3帧恢复为无限步。这里的完成只支持继续做计划内的径向拖拽，不是完整行为验收；未覆盖ground、window或长期碰撞。颈压力门仍未满足。

运行：

```bash
bash data/investigations/rehaul-2026-09/behavior-prototype/candidate-coupled-material-step/run-self-contact-first3.sh
```

完整数据见`results.json`，终端摘要见`run.log`。
